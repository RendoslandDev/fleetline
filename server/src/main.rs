use std::{env, net::SocketAddr, time::Duration};

use anyhow::{Context, anyhow};
use argon2::{
    Argon2,
    password_hash::{PasswordHash, PasswordHasher, PasswordVerifier, SaltString, rand_core::OsRng},
};
use aws_config::{BehaviorVersion, Region};
use aws_credential_types::Credentials;
use aws_sdk_s3::{Client as S3Client, presigning::PresigningConfig, primitives::ByteStream};
use axum::{
    Json, Router,
    body::Body,
    extract::{DefaultBodyLimit, Extension, Multipart, Path, Request, State},
    http::{HeaderValue, StatusCode},
    middleware::{self, Next},
    response::{IntoResponse, Response},
    routing::{get, patch, post},
};
use chrono::{DateTime, Utc};
use jsonwebtoken::{DecodingKey, EncodingKey, Header, Validation, decode, encode};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sqlx::{PgPool, Row, postgres::PgPoolOptions};
use tower_http::{cors::CorsLayer, trace::TraceLayer};
use tracing::{error, info};
use uuid::Uuid;

#[derive(Clone)]
struct AppState {
    db: PgPool,
    s3: S3Client,
    bucket: String,
    jwt_secret: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct Claims {
    sub: String,
    email: String,
    role: String,
    exp: usize,
}

#[derive(Debug)]
struct ApiError {
    status: StatusCode,
    message: String,
}

impl ApiError {
    fn new(status: StatusCode, message: impl Into<String>) -> Self {
        Self {
            status,
            message: message.into(),
        }
    }

    fn internal(error: impl std::fmt::Display) -> Self {
        error!(%error, "request failed");
        Self::new(
            StatusCode::INTERNAL_SERVER_ERROR,
            "The request could not be completed",
        )
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        (self.status, Json(json!({ "error": self.message }))).into_response()
    }
}

#[derive(Deserialize)]
struct LoginRequest {
    email: String,
    password: String,
}

#[derive(Serialize)]
struct LoginResponse {
    token: String,
    user: UserResponse,
}

#[derive(Serialize)]
struct UserResponse {
    id: Uuid,
    email: String,
    role: String,
}

#[derive(Deserialize)]
struct AttendanceRequest {
    event: String,
}

#[derive(Serialize)]
struct AttendanceResponse {
    id: Uuid,
    event: String,
    recorded_at: DateTime<Utc>,
}

#[derive(Serialize)]
struct AdminAttendanceResponse {
    id: Uuid,
    user_id: Uuid,
    driver_email: String,
    event: String,
    recorded_at: DateTime<Utc>,
}

#[derive(Serialize)]
struct ReportResponse {
    id: Uuid,
    user_id: Uuid,
    driver_email: String,
    category: String,
    title: String,
    details: String,
    status: String,
    admin_note: Option<String>,
    submitted_at: DateTime<Utc>,
    has_audio: bool,
}

#[derive(Deserialize)]
struct ReviewRequest {
    status: String,
    admin_note: Option<String>,
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    dotenvy::dotenv().ok();
    tracing_subscriber::fmt()
        .with_env_filter(
            env::var("RUST_LOG").unwrap_or_else(|_| "transport_api=info,tower_http=info".into()),
        )
        .init();

    let database_url = required_env("DATABASE_URL")?;
    let jwt_secret = required_env("JWT_SECRET")?;
    if jwt_secret.len() < 32 {
        return Err(anyhow!("JWT_SECRET must be at least 32 characters long"));
    }
    let db = PgPoolOptions::new()
        .max_connections(10)
        .connect(&database_url)
        .await
        .context("connecting to PostgreSQL")?;
    sqlx::migrate!("./migrations").run(&db).await?;
    seed_account(&db, "ADMIN_EMAIL", "ADMIN_PASSWORD", "admin").await?;
    seed_account(&db, "DEMO_DRIVER_EMAIL", "DEMO_DRIVER_PASSWORD", "driver").await?;

    let credentials = Credentials::new(
        required_env("S3_ACCESS_KEY")?,
        required_env("S3_SECRET_KEY")?,
        None,
        None,
        "transport-api",
    );
    let aws_config = aws_config::defaults(BehaviorVersion::latest())
        .region(Region::new(
            env::var("S3_REGION").unwrap_or_else(|_| "us-east-1".into()),
        ))
        .credentials_provider(credentials)
        .load()
        .await;
    let mut s3_builder = aws_sdk_s3::config::Builder::from(&aws_config).force_path_style(true);
    if let Ok(endpoint) = env::var("S3_ENDPOINT") {
        s3_builder = s3_builder.endpoint_url(endpoint);
    }
    let state = AppState {
        db,
        s3: S3Client::from_conf(s3_builder.build()),
        bucket: required_env("S3_BUCKET")?,
        jwt_secret,
    };

    let protected = Router::new()
        .route("/me", get(me))
        .route("/attendance", get(list_attendance).post(record_attendance))
        .route("/admin/attendance", get(list_all_attendance))
        .route("/reports", get(list_my_reports).post(create_report))
        .route("/admin/reports", get(list_all_reports))
        .route("/admin/reports/{id}/review", patch(review_report))
        .route("/admin/reports/{id}/audio", get(get_report_audio))
        .layer(DefaultBodyLimit::max(25 * 1024 * 1024))
        .layer(middleware::from_fn_with_state(state.clone(), authenticate));
    let app = Router::new()
        .route("/health", get(|| async { Json(json!({ "status": "ok" })) }))
        .route("/auth/login", post(login))
        .merge(protected)
        .layer(cors_layer())
        .layer(TraceLayer::new_for_http())
        .with_state(state);

    let address: SocketAddr = format!(
        "{}:{}",
        env::var("HOST").unwrap_or_else(|_| "0.0.0.0".into()),
        env::var("PORT").unwrap_or_else(|_| "3000".into())
    )
    .parse()
    .context("parsing HOST/PORT")?;
    let listener = tokio::net::TcpListener::bind(address).await?;
    info!(%address, "transport API listening");
    axum::serve(listener, app).await?;
    Ok(())
}

fn required_env(name: &str) -> anyhow::Result<String> {
    env::var(name).with_context(|| format!("missing required environment variable {name}"))
}

fn cors_layer() -> CorsLayer {
    let origins: Vec<HeaderValue> = env::var("CORS_ORIGINS")
        .unwrap_or_default()
        .split(',')
        .filter_map(|origin| origin.trim().parse().ok())
        .collect();
    CorsLayer::new()
        .allow_origin(origins)
        .allow_methods([
            axum::http::Method::GET,
            axum::http::Method::POST,
            axum::http::Method::PATCH,
        ])
        .allow_headers([
            axum::http::header::AUTHORIZATION,
            axum::http::header::CONTENT_TYPE,
        ])
}

async fn seed_account(
    db: &PgPool,
    email_key: &str,
    password_key: &str,
    role: &str,
) -> anyhow::Result<()> {
    let (Ok(email), Ok(password)) = (env::var(email_key), env::var(password_key)) else {
        return Ok(());
    };
    let email = email.trim().to_lowercase();
    if email.is_empty() || password.is_empty() {
        return Ok(());
    }
    let existing = sqlx::query("SELECT id FROM users WHERE email = $1")
        .bind(&email)
        .fetch_optional(db)
        .await?;
    if existing.is_some() {
        return Ok(());
    }
    let salt = SaltString::generate(&mut OsRng);
    let password_hash = Argon2::default()
        .hash_password(password.as_bytes(), &salt)
        .map_err(|error| anyhow!("hashing seeded account password: {error}"))?
        .to_string();
    sqlx::query("INSERT INTO users (id, email, password_hash, role) VALUES ($1, $2, $3, $4)")
        .bind(Uuid::new_v4())
        .bind(email)
        .bind(password_hash)
        .bind(role)
        .execute(db)
        .await?;
    info!(role, "seeded account");
    Ok(())
}

async fn authenticate(
    State(state): State<AppState>,
    mut request: Request<Body>,
    next: Next,
) -> Result<Response, ApiError> {
    let token = request
        .headers()
        .get(axum::http::header::AUTHORIZATION)
        .and_then(|value| value.to_str().ok())
        .and_then(|value| value.strip_prefix("Bearer "))
        .ok_or_else(|| ApiError::new(StatusCode::UNAUTHORIZED, "A bearer token is required"))?;
    let claims = decode::<Claims>(
        token,
        &DecodingKey::from_secret(state.jwt_secret.as_bytes()),
        &Validation::default(),
    )
    .map_err(|_| {
        ApiError::new(
            StatusCode::UNAUTHORIZED,
            "The access token is invalid or expired",
        )
    })?
    .claims;
    request.extensions_mut().insert(claims);
    Ok(next.run(request).await)
}

async fn login(
    State(state): State<AppState>,
    Json(request): Json<LoginRequest>,
) -> Result<Json<LoginResponse>, ApiError> {
    let row = sqlx::query("SELECT id, email, password_hash, role FROM users WHERE email = $1")
        .bind(request.email.trim().to_lowercase())
        .fetch_optional(&state.db)
        .await
        .map_err(ApiError::internal)?
        .ok_or_else(|| ApiError::new(StatusCode::UNAUTHORIZED, "Email or password is incorrect"))?;
    let id: Uuid = row.try_get("id").map_err(ApiError::internal)?;
    let email: String = row.try_get("email").map_err(ApiError::internal)?;
    let hash: String = row.try_get("password_hash").map_err(ApiError::internal)?;
    let role: String = row.try_get("role").map_err(ApiError::internal)?;
    let parsed_hash = PasswordHash::new(&hash)
        .map_err(|error| ApiError::internal(format!("invalid stored password hash: {error}")))?;
    Argon2::default()
        .verify_password(request.password.as_bytes(), &parsed_hash)
        .map_err(|_| ApiError::new(StatusCode::UNAUTHORIZED, "Email or password is incorrect"))?;

    let claims = Claims {
        sub: id.to_string(),
        email: email.clone(),
        role: role.clone(),
        exp: (Utc::now() + chrono::Duration::hours(12)).timestamp() as usize,
    };
    let token = encode(
        &Header::default(),
        &claims,
        &EncodingKey::from_secret(state.jwt_secret.as_bytes()),
    )
    .map_err(ApiError::internal)?;
    Ok(Json(LoginResponse {
        token,
        user: UserResponse { id, email, role },
    }))
}

async fn me(Extension(claims): Extension<Claims>) -> Result<Json<UserResponse>, ApiError> {
    Ok(Json(UserResponse {
        id: parse_user_id(&claims)?,
        email: claims.email,
        role: claims.role,
    }))
}

async fn record_attendance(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
    Json(request): Json<AttendanceRequest>,
) -> Result<(StatusCode, Json<AttendanceResponse>), ApiError> {
    require_driver(&claims)?;
    if request.event != "check_in" && request.event != "check_out" {
        return Err(ApiError::new(
            StatusCode::BAD_REQUEST,
            "event must be check_in or check_out",
        ));
    }
    let user_id = parse_user_id(&claims)?;
    let mut transaction = state.db.begin().await.map_err(ApiError::internal)?;
    sqlx::query("SELECT id FROM users WHERE id = $1 FOR UPDATE")
        .bind(user_id)
        .fetch_one(&mut *transaction)
        .await
        .map_err(ApiError::internal)?;
    let latest = sqlx::query(
        "SELECT event FROM attendance WHERE user_id = $1 ORDER BY recorded_at DESC LIMIT 1",
    )
    .bind(user_id)
    .fetch_optional(&mut *transaction)
    .await
    .map_err(ApiError::internal)?;
    let latest_event = latest
        .map(|row| row.try_get::<String, _>("event"))
        .transpose()
        .map_err(ApiError::internal)?;
    if request.event == "check_in" && latest_event.as_deref() == Some("check_in") {
        return Err(ApiError::new(
            StatusCode::CONFLICT,
            "You are already checked in",
        ));
    }
    if request.event == "check_out" && latest_event.as_deref() != Some("check_in") {
        return Err(ApiError::new(
            StatusCode::CONFLICT,
            "Check in before recording a check out",
        ));
    }

    let id = Uuid::new_v4();
    let row = sqlx::query(
        "INSERT INTO attendance (id, user_id, event) VALUES ($1, $2, $3) RETURNING recorded_at",
    )
    .bind(id)
    .bind(user_id)
    .bind(&request.event)
    .fetch_one(&mut *transaction)
    .await
    .map_err(ApiError::internal)?;
    let recorded_at = row.try_get("recorded_at").map_err(ApiError::internal)?;
    transaction.commit().await.map_err(ApiError::internal)?;
    Ok((
        StatusCode::CREATED,
        Json(AttendanceResponse {
            id,
            event: request.event,
            recorded_at,
        }),
    ))
}

async fn list_attendance(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
) -> Result<Json<Vec<AttendanceResponse>>, ApiError> {
    let rows = sqlx::query(
        "SELECT id, event, recorded_at FROM attendance WHERE user_id = $1 ORDER BY recorded_at DESC LIMIT 100",
    )
    .bind(parse_user_id(&claims)?)
    .fetch_all(&state.db)
    .await
    .map_err(ApiError::internal)?;
    let records = rows
        .into_iter()
        .map(|row| {
            Ok(AttendanceResponse {
                id: row.try_get("id").map_err(ApiError::internal)?,
                event: row.try_get("event").map_err(ApiError::internal)?,
                recorded_at: row.try_get("recorded_at").map_err(ApiError::internal)?,
            })
        })
        .collect::<Result<Vec<_>, ApiError>>()?;
    Ok(Json(records))
}

async fn list_all_attendance(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
) -> Result<Json<Vec<AdminAttendanceResponse>>, ApiError> {
    require_admin(&claims)?;
    let rows = sqlx::query(
        "SELECT a.id, a.user_id, u.email AS driver_email, a.event, a.recorded_at \
         FROM attendance a JOIN users u ON u.id = a.user_id \
         ORDER BY a.recorded_at DESC LIMIT 250",
    )
    .fetch_all(&state.db)
    .await
    .map_err(ApiError::internal)?;
    let records = rows
        .into_iter()
        .map(|row| {
            Ok(AdminAttendanceResponse {
                id: row.try_get("id").map_err(ApiError::internal)?,
                user_id: row.try_get("user_id").map_err(ApiError::internal)?,
                driver_email: row.try_get("driver_email").map_err(ApiError::internal)?,
                event: row.try_get("event").map_err(ApiError::internal)?,
                recorded_at: row.try_get("recorded_at").map_err(ApiError::internal)?,
            })
        })
        .collect::<Result<Vec<_>, ApiError>>()?;
    Ok(Json(records))
}

async fn create_report(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
    mut multipart: Multipart,
) -> Result<(StatusCode, Json<ReportResponse>), ApiError> {
    require_driver(&claims)?;
    let mut category = None;
    let mut title = None;
    let mut details = None;
    let mut audio: Option<(String, String, Vec<u8>)> = None;
    while let Some(field) = multipart
        .next_field()
        .await
        .map_err(|error| ApiError::new(StatusCode::BAD_REQUEST, error.to_string()))?
    {
        let name = field.name().unwrap_or_default().to_owned();
        if name == "audio" {
            let filename = field.file_name().unwrap_or("voice-note.m4a").to_owned();
            let content_type = field.content_type().unwrap_or("audio/mp4").to_owned();
            let bytes = field
                .bytes()
                .await
                .map_err(|error| ApiError::new(StatusCode::BAD_REQUEST, error.to_string()))?;
            if bytes.len() > 20 * 1024 * 1024 {
                return Err(ApiError::new(
                    StatusCode::PAYLOAD_TOO_LARGE,
                    "Audio recordings must be 20 MB or smaller",
                ));
            }
            audio = Some((filename, content_type, bytes.to_vec()));
        } else {
            let value = field
                .text()
                .await
                .map_err(|error| ApiError::new(StatusCode::BAD_REQUEST, error.to_string()))?;
            match name.as_str() {
                "category" => category = Some(value),
                "title" => title = Some(value),
                "details" => details = Some(value),
                _ => {}
            }
        }
    }
    let category = category.unwrap_or_default();
    if !["report", "prestart", "incident"].contains(&category.as_str()) {
        return Err(ApiError::new(
            StatusCode::BAD_REQUEST,
            "category must be report, prestart, or incident",
        ));
    }
    let title = title.unwrap_or_default().trim().to_owned();
    let details = details.unwrap_or_default().trim().to_owned();
    if title.is_empty() || details.is_empty() {
        return Err(ApiError::new(
            StatusCode::BAD_REQUEST,
            "title and details are required",
        ));
    }
    let user_id = parse_user_id(&claims)?;
    let id = Uuid::new_v4();
    let audio_key = if let Some((filename, content_type, bytes)) = audio {
        let extension = filename
            .rsplit_once('.')
            .map(|(_, extension)| extension.to_ascii_lowercase())
            .filter(|extension| {
                extension
                    .chars()
                    .all(|character| character.is_ascii_alphanumeric())
            })
            .unwrap_or_else(|| "m4a".into());
        let key = format!("reports/{user_id}/{id}.{extension}");
        state
            .s3
            .put_object()
            .bucket(&state.bucket)
            .key(&key)
            .content_type(content_type)
            .body(ByteStream::from(bytes))
            .send()
            .await
            .map_err(|error| ApiError::internal(format!("uploading audio evidence: {error}")))?;
        Some(key)
    } else {
        None
    };
    let inserted = sqlx::query(
        "INSERT INTO reports (id, user_id, category, title, details, audio_key) \
         VALUES ($1, $2, $3, $4, $5, $6) RETURNING submitted_at, status, admin_note",
    )
    .bind(id)
    .bind(user_id)
    .bind(&category)
    .bind(&title)
    .bind(&details)
    .bind(&audio_key)
    .fetch_one(&state.db)
    .await;
    let row = match inserted {
        Ok(row) => row,
        Err(error) => {
            if let Some(key) = &audio_key {
                if let Err(cleanup_error) = state
                    .s3
                    .delete_object()
                    .bucket(&state.bucket)
                    .key(key)
                    .send()
                    .await
                {
                    error!(%cleanup_error, "failed to remove unreferenced audio object");
                }
            }
            return Err(ApiError::internal(error));
        }
    };
    Ok((
        StatusCode::CREATED,
        Json(ReportResponse {
            id,
            user_id,
            driver_email: claims.email,
            category,
            title,
            details,
            status: row.try_get("status").map_err(ApiError::internal)?,
            admin_note: row.try_get("admin_note").map_err(ApiError::internal)?,
            submitted_at: row.try_get("submitted_at").map_err(ApiError::internal)?,
            has_audio: audio_key.is_some(),
        }),
    ))
}

async fn list_my_reports(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
) -> Result<Json<Vec<ReportResponse>>, ApiError> {
    let rows = sqlx::query(
        "SELECT r.id, r.user_id, u.email AS driver_email, r.category, r.title, r.details, \
         r.status, r.admin_note, r.submitted_at, (r.audio_key IS NOT NULL) AS has_audio \
         FROM reports r JOIN users u ON u.id = r.user_id \
         WHERE r.user_id = $1 ORDER BY r.submitted_at DESC LIMIT 100",
    )
    .bind(parse_user_id(&claims)?)
    .fetch_all(&state.db)
    .await
    .map_err(ApiError::internal)?;
    rows_to_reports(rows).map(Json)
}

async fn list_all_reports(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
) -> Result<Json<Vec<ReportResponse>>, ApiError> {
    require_admin(&claims)?;
    let rows = sqlx::query(
        "SELECT r.id, r.user_id, u.email AS driver_email, r.category, r.title, r.details, \
         r.status, r.admin_note, r.submitted_at, (r.audio_key IS NOT NULL) AS has_audio \
         FROM reports r JOIN users u ON u.id = r.user_id \
         ORDER BY (r.status = 'pending') DESC, r.submitted_at DESC LIMIT 250",
    )
    .fetch_all(&state.db)
    .await
    .map_err(ApiError::internal)?;
    rows_to_reports(rows).map(Json)
}

async fn review_report(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
    Path(id): Path<Uuid>,
    Json(request): Json<ReviewRequest>,
) -> Result<Json<ReportResponse>, ApiError> {
    require_admin(&claims)?;
    if !["verified", "needs_follow_up"].contains(&request.status.as_str()) {
        return Err(ApiError::new(
            StatusCode::BAD_REQUEST,
            "status must be verified or needs_follow_up",
        ));
    }
    let mut transaction = state.db.begin().await.map_err(ApiError::internal)?;
    let row = sqlx::query(
        "UPDATE reports SET status = $1, admin_note = $2, reviewed_at = now(), reviewed_by = $3 \
         WHERE id = $4 \
         RETURNING id, user_id, category, title, details, status, admin_note, submitted_at, \
         (audio_key IS NOT NULL) AS has_audio",
    )
    .bind(&request.status)
    .bind(&request.admin_note)
    .bind(parse_user_id(&claims)?)
    .bind(id)
    .fetch_optional(&mut *transaction)
    .await
    .map_err(ApiError::internal)?
    .ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "Report not found"))?;
    let user_id: Uuid = row.try_get("user_id").map_err(ApiError::internal)?;
    let user = sqlx::query("SELECT email FROM users WHERE id = $1")
        .bind(user_id)
        .fetch_one(&mut *transaction)
        .await
        .map_err(ApiError::internal)?;
    sqlx::query(
        "INSERT INTO report_reviews (id, report_id, reviewer_id, status, admin_note) \
         VALUES ($1, $2, $3, $4, $5)",
    )
    .bind(Uuid::new_v4())
    .bind(id)
    .bind(parse_user_id(&claims)?)
    .bind(&request.status)
    .bind(&request.admin_note)
    .execute(&mut *transaction)
    .await
    .map_err(ApiError::internal)?;
    transaction.commit().await.map_err(ApiError::internal)?;
    Ok(Json(ReportResponse {
        id: row.try_get("id").map_err(ApiError::internal)?,
        user_id,
        driver_email: user.try_get("email").map_err(ApiError::internal)?,
        category: row.try_get("category").map_err(ApiError::internal)?,
        title: row.try_get("title").map_err(ApiError::internal)?,
        details: row.try_get("details").map_err(ApiError::internal)?,
        status: row.try_get("status").map_err(ApiError::internal)?,
        admin_note: row.try_get("admin_note").map_err(ApiError::internal)?,
        submitted_at: row.try_get("submitted_at").map_err(ApiError::internal)?,
        has_audio: row.try_get("has_audio").map_err(ApiError::internal)?,
    }))
}

async fn get_report_audio(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
    Path(id): Path<Uuid>,
) -> Result<Json<Value>, ApiError> {
    require_admin(&claims)?;
    let row = sqlx::query("SELECT audio_key FROM reports WHERE id = $1")
        .bind(id)
        .fetch_optional(&state.db)
        .await
        .map_err(ApiError::internal)?
        .ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, "Report not found"))?;
    let key: Option<String> = row.try_get("audio_key").map_err(ApiError::internal)?;
    let key = key.ok_or_else(|| {
        ApiError::new(StatusCode::NOT_FOUND, "This report has no audio recording")
    })?;

    let presigning =
        PresigningConfig::expires_in(Duration::from_secs(300)).map_err(ApiError::internal)?;
    let url = state
        .s3
        .get_object()
        .bucket(&state.bucket)
        .key(key)
        .presigned(presigning)
        .await
        .map_err(ApiError::internal)?
        .uri()
        .to_string();
    Ok(Json(json!({ "url": url, "expires_in_seconds": 300 })))
}

fn rows_to_reports(rows: Vec<sqlx::postgres::PgRow>) -> Result<Vec<ReportResponse>, ApiError> {
    rows.into_iter()
        .map(|row| {
            Ok(ReportResponse {
                id: row.try_get("id").map_err(ApiError::internal)?,
                user_id: row.try_get("user_id").map_err(ApiError::internal)?,
                driver_email: row.try_get("driver_email").map_err(ApiError::internal)?,
                category: row.try_get("category").map_err(ApiError::internal)?,
                title: row.try_get("title").map_err(ApiError::internal)?,
                details: row.try_get("details").map_err(ApiError::internal)?,
                status: row.try_get("status").map_err(ApiError::internal)?,
                admin_note: row.try_get("admin_note").map_err(ApiError::internal)?,
                submitted_at: row.try_get("submitted_at").map_err(ApiError::internal)?,
                has_audio: row.try_get("has_audio").map_err(ApiError::internal)?,
            })
        })
        .collect()
}

fn parse_user_id(claims: &Claims) -> Result<Uuid, ApiError> {
    Uuid::parse_str(&claims.sub)
        .map_err(|_| ApiError::new(StatusCode::UNAUTHORIZED, "The access token is invalid"))
}

fn require_driver(claims: &Claims) -> Result<(), ApiError> {
    if claims.role == "driver" {
        Ok(())
    } else {
        Err(ApiError::new(
            StatusCode::FORBIDDEN,
            "This action is for driver accounts",
        ))
    }
}

fn require_admin(claims: &Claims) -> Result<(), ApiError> {
    if claims.role == "admin" {
        Ok(())
    } else {
        Err(ApiError::new(
            StatusCode::FORBIDDEN,
            "Administrator access is required",
        ))
    }
}
