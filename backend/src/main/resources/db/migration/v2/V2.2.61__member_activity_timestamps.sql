ALTER TABLE member
    ADD COLUMN last_login_at  DATETIME(6) NULL,
    ADD COLUMN last_active_at DATETIME(6) NULL;

-- Members without any refresh token keep NULL, which the admin UI shows as "no record".
UPDATE member m
    JOIN (SELECT member_id,
                 MAX(created_date) AS last_login,
                 MAX(GREATEST(COALESCE(last_used, created_date), COALESCE(created_date, last_used))) AS last_active
          FROM refresh_token
          WHERE member_id IS NOT NULL
          GROUP BY member_id) t ON t.member_id = m.id
SET m.last_login_at  = t.last_login,
    m.last_active_at = t.last_active;

CREATE INDEX idx_member_last_active_at ON member (last_active_at);
CREATE INDEX idx_member_last_login_at ON member (last_login_at);
