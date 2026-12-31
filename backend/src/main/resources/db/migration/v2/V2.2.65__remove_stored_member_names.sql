-- Schedule history keeps member ids only, and admin logs drop deleted members unless a report needs the row.
-- The data changes come first: they are safe to run again, while the dropped columns are not.

-- Tagged members in stored snapshots: "tags":[{"id":1,"name":"x"}] becomes "tagIds":[1].
UPDATE schedule_revision
SET snapshot_json = JSON_SET(
        JSON_REMOVE(snapshot_json, '$.tags'),
        '$.tagIds',
        COALESCE(JSON_EXTRACT(snapshot_json, '$.tags[*].id'), JSON_ARRAY())
    )
WHERE JSON_CONTAINS_PATH(snapshot_json, 'one', '$.tags');

-- Admin actions about a deleted member that no report refers to.
DELETE
FROM admin_action_log
WHERE target_member_id IS NULL
  AND report_id IS NULL
  AND target_member_name IS NOT NULL;

ALTER TABLE schedule
    DROP COLUMN created_by_name,
    DROP COLUMN last_edited_by_name;

ALTER TABLE schedule_revision
    DROP COLUMN actor_name;
