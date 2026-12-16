CREATE TABLE wf_user (
  id VARCHAR(36) PRIMARY KEY,
  username VARCHAR(32) NOT NULL UNIQUE,
  password_hash VARCHAR(100) NOT NULL,
  created_ms BIGINT NOT NULL,
  high_seq BIGINT NOT NULL DEFAULT 0
);
CREATE TABLE wf_token (
  digest CHAR(64) PRIMARY KEY,
  user_id VARCHAR(36) NOT NULL,
  expires_ms BIGINT NOT NULL,
  CONSTRAINT fk_token_user FOREIGN KEY (user_id) REFERENCES wf_user(id)
);
CREATE INDEX idx_token_exp ON wf_token(expires_ms);
CREATE TABLE wf_operation (
  owner_id VARCHAR(36) NOT NULL,
  seq_no BIGINT NOT NULL,
  op_id VARCHAR(36) NOT NULL,
  kind VARCHAR(16) NOT NULL,
  entity_key VARCHAR(100) NOT NULL,
  device_id VARCHAR(36) NOT NULL,
  source_ms BIGINT NOT NULL,
  effective_ms BIGINT NOT NULL,
  payload MEDIUMTEXT NOT NULL,
  PRIMARY KEY (owner_id,seq_no),
  CONSTRAINT uq_owner_op UNIQUE(owner_id,op_id),
  CONSTRAINT fk_op_owner FOREIGN KEY (owner_id) REFERENCES wf_user(id)
);
CREATE INDEX idx_wf_entity ON wf_operation(owner_id,kind,entity_key,seq_no);
