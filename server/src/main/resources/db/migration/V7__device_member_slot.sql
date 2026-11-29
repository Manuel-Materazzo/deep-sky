-- ADR-0013 / IR-02: Per-partner member slot ('A' / 'B') for stable authorship and push targeting.

ALTER TABLE devices
    ADD COLUMN member_slot VARCHAR(1) NULL CHECK (member_slot IN ('A', 'B'));

ALTER TABLE pairing_invites
    ADD COLUMN target_member_slot VARCHAR(1) NULL CHECK (target_member_slot IN ('A', 'B'));

UPDATE devices
SET member_slot = 'A'
WHERE enrolled_via = 'INVITE_INIT'
  AND member_slot IS NULL;

UPDATE devices
SET member_slot = 'B'
WHERE enrolled_via = 'INVITE_JOIN'
  AND member_slot IS NULL;

-- Two passes handle chained ENROLLMENT devices without needing recursive CTEs.
UPDATE devices d
SET member_slot = c.member_slot
FROM pairing_invites i
JOIN devices c ON c.id = i.creator_device_id
WHERE i.accepted_device_id = d.id
  AND d.enrolled_via = 'ENROLLMENT'
  AND d.member_slot IS NULL
  AND c.member_slot IS NOT NULL;

UPDATE devices d
SET member_slot = c.member_slot
FROM pairing_invites i
JOIN devices c ON c.id = i.creator_device_id
WHERE i.accepted_device_id = d.id
  AND d.enrolled_via = 'ENROLLMENT'
  AND d.member_slot IS NULL
  AND c.member_slot IS NOT NULL;
