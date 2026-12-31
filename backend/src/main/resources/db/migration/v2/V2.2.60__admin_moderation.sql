ALTER TABLE content_report
    ADD COLUMN actions                  VARCHAR(200) NULL,
    ADD COLUMN dismiss_reason           VARCHAR(30)  NULL,
    ADD COLUMN snapshot_photo_path      VARCHAR(255) NULL,
    ADD COLUMN snapshot_photo_purged_at DATETIME(6)  NULL;

CREATE INDEX idx_content_report_target_status ON content_report (target_type, target_id, status);

CREATE TABLE admin_action_log
(
    id                 BIGINT       NOT NULL AUTO_INCREMENT PRIMARY KEY,
    actor_id           BIGINT       NULL,
    actor_name         VARCHAR(50)  NOT NULL,
    target_member_id   BIGINT       NULL,
    target_member_name VARCHAR(50)  NULL,
    report_id          CHAR(36)     NULL,
    action             VARCHAR(40)  NOT NULL,
    reason             VARCHAR(500) NULL,
    details            LONGTEXT     NULL,
    created_at         DATETIME(6)  NOT NULL,
    CONSTRAINT fk_admin_action_log_actor FOREIGN KEY (actor_id) REFERENCES member (id) ON DELETE SET NULL,
    CONSTRAINT fk_admin_action_log_target FOREIGN KEY (target_member_id) REFERENCES member (id) ON DELETE SET NULL
);

CREATE INDEX idx_admin_action_log_target_created ON admin_action_log (target_member_id, created_at);
CREATE INDEX idx_admin_action_log_report_created ON admin_action_log (report_id, created_at);
