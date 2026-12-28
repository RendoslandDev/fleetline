CREATE TABLE users (
    id UUID PRIMARY KEY,
    email TEXT NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    role TEXT NOT NULL CHECK (role IN ('driver', 'admin')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE attendance (
    id UUID PRIMARY KEY,
    user_id UUID NOT NULL REFERENCES users(id),
    event TEXT NOT NULL CHECK (event IN ('check_in', 'check_out')),
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX attendance_user_recorded_at_idx
    ON attendance (user_id, recorded_at DESC);

CREATE TABLE reports (
    id UUID PRIMARY KEY,
    user_id UUID NOT NULL REFERENCES users(id),
    category TEXT NOT NULL CHECK (category IN ('report', 'prestart', 'incident')),
    title TEXT NOT NULL,
    details TEXT NOT NULL,
    audio_key TEXT,
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'verified', 'needs_follow_up')),
    admin_note TEXT,
    submitted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    reviewed_at TIMESTAMPTZ,
    reviewed_by UUID REFERENCES users(id)
);

CREATE INDEX reports_submitted_at_idx ON reports (submitted_at DESC);

CREATE TABLE report_reviews (
    id UUID PRIMARY KEY,
    report_id UUID NOT NULL REFERENCES reports(id),
    reviewer_id UUID NOT NULL REFERENCES users(id),
    status TEXT NOT NULL CHECK (status IN ('verified', 'needs_follow_up')),
    admin_note TEXT,
    reviewed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX report_reviews_report_reviewed_at_idx
    ON report_reviews (report_id, reviewed_at DESC);
