CREATE TABLE IF NOT EXISTS ewe_job_types (
 name VARCHAR(64) PRIMARY KEY, provider VARCHAR(64) NOT NULL, definition LONGTEXT NOT NULL
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_jobs (
 name VARCHAR(64) PRIMARY KEY, provider VARCHAR(64) NOT NULL, definition LONGTEXT NOT NULL
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_employees (
 job VARCHAR(64) NOT NULL, character_id INT UNSIGNED NOT NULL,
 role_name VARCHAR(64) NOT NULL, overrides_json LONGTEXT NOT NULL,
 is_primary TINYINT NOT NULL DEFAULT 0, suspended TINYINT NOT NULL DEFAULT 0,
 hired_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
 PRIMARY KEY(job,character_id), INDEX(character_id),
 FOREIGN KEY(character_id) REFERENCES ewe_characters(id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_employment_logs (
 id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, job VARCHAR(64) NOT NULL,
 actor INT UNSIGNED NOT NULL, employee INT UNSIGNED NOT NULL,
 action_name VARCHAR(64) NOT NULL, details LONGTEXT NOT NULL,
 created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP, INDEX(job,id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_duty_logs (
 id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, job VARCHAR(64) NOT NULL,
 character_id INT UNSIGNED NOT NULL, started_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
 ended_at DATETIME NULL, INDEX(character_id,job,ended_at)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_currencies (
 code VARCHAR(16) PRIMARY KEY, provider VARCHAR(64) NOT NULL, definition LONGTEXT NOT NULL
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_account_types (
 name VARCHAR(64) PRIMARY KEY, provider VARCHAR(64) NOT NULL, definition LONGTEXT NOT NULL
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_financial_accounts (
 id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY, account_number VARCHAR(40) NOT NULL UNIQUE,
 owner_type VARCHAR(32) NOT NULL, owner_id VARCHAR(64) NOT NULL,
 account_type VARCHAR(64) NOT NULL, currency VARCHAR(16) NOT NULL,
 label VARCHAR(80) NOT NULL, balance DECIMAL(60,0) NOT NULL DEFAULT 0,
 status VARCHAR(16) NOT NULL DEFAULT 'active', metadata LONGTEXT NOT NULL,
 created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
 INDEX(owner_type,owner_id,currency), FOREIGN KEY(currency) REFERENCES ewe_currencies(code),
 FOREIGN KEY(account_type) REFERENCES ewe_account_types(name)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_financial_members (
 account_id INT UNSIGNED NOT NULL, character_id INT UNSIGNED NOT NULL,
 permissions LONGTEXT NOT NULL, PRIMARY KEY(account_id,character_id), INDEX(character_id),
 FOREIGN KEY(account_id) REFERENCES ewe_financial_accounts(id),
 FOREIGN KEY(character_id) REFERENCES ewe_characters(id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_financial_defaults (
 character_id INT UNSIGNED NOT NULL, currency VARCHAR(16) NOT NULL, account_id INT UNSIGNED NOT NULL,
 PRIMARY KEY(character_id,currency), FOREIGN KEY(account_id) REFERENCES ewe_financial_accounts(id),
 FOREIGN KEY(character_id) REFERENCES ewe_characters(id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_transactions (
 id VARCHAR(40) PRIMARY KEY, provider VARCHAR(64) NOT NULL, reference_key VARCHAR(128) NOT NULL,
 actor INT UNSIGNED NOT NULL, action_name VARCHAR(32) NOT NULL,
 currency VARCHAR(16) NOT NULL, amount DECIMAL(60,0) NOT NULL,
 description VARCHAR(160) NOT NULL, metadata LONGTEXT NOT NULL,
 created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
 UNIQUE KEY payment(provider,reference_key), INDEX(actor,created_at)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_transaction_entries (
 id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, transaction_id VARCHAR(40) NOT NULL,
 account_id INT UNSIGNED NOT NULL, previous_balance DECIMAL(60,0) NOT NULL,
 resulting_balance DECIMAL(60,0) NOT NULL, INDEX(account_id,id),
 FOREIGN KEY(transaction_id) REFERENCES ewe_transactions(id),
 FOREIGN KEY(account_id) REFERENCES ewe_financial_accounts(id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS ewe_bank_settings (
 name VARCHAR(32) PRIMARY KEY, setting VARCHAR(64) NOT NULL
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_bank_holders (
 holder VARCHAR(96) PRIMARY KEY, digits CHAR(7) NOT NULL UNIQUE
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_bank_numbers (
 token VARCHAR(40) PRIMARY KEY, public_number VARCHAR(40) NOT NULL,
 digits VARCHAR(40) NOT NULL UNIQUE, holder VARCHAR(96) NOT NULL,
 suffix SMALLINT UNSIGNED NOT NULL, bank_name VARCHAR(64) NOT NULL,
 branch_name VARCHAR(64) NOT NULL, UNIQUE KEY holder_sequence(holder,suffix)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_bank_invites (
 account_id INT UNSIGNED NOT NULL, character_id INT UNSIGNED NOT NULL,
 inviter INT UNSIGNED NOT NULL, permissions LONGTEXT NOT NULL,
 PRIMARY KEY(account_id,character_id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_bank_close_votes (
 account_id INT UNSIGNED NOT NULL, character_id INT UNSIGNED NOT NULL,
 PRIMARY KEY(account_id,character_id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_bank_policy (
 id TINYINT PRIMARY KEY, definition LONGTEXT NOT NULL
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_bank_credit_history (
 id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, subject VARCHAR(96) NOT NULL,
 provider VARCHAR(64) NOT NULL, reference_key VARCHAR(128) NOT NULL,
 event_name VARCHAR(64) NOT NULL, reason VARCHAR(160) NOT NULL,
 points INT NOT NULL, score INT NOT NULL, issued BIGINT NOT NULL,
 UNIQUE KEY once_only(subject,provider,reference_key), INDEX(subject,issued)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_bank_loans (
 id CHAR(36) PRIMARY KEY, borrower VARCHAR(96) NOT NULL, merchant VARCHAR(96) NOT NULL,
 provider VARCHAR(64) NOT NULL, reference_key VARCHAR(128) NOT NULL, product VARCHAR(64) NOT NULL,
 lender VARCHAR(64) NOT NULL, currency VARCHAR(16) NOT NULL, repayment INT UNSIGNED NOT NULL,
 principal BIGINT NOT NULL, outstanding BIGINT NOT NULL, accrued BIGINT NOT NULL DEFAULT 0,
 status VARCHAR(16) NOT NULL, next_due BIGINT NOT NULL, terms LONGTEXT NOT NULL,
 UNIQUE KEY origin(provider,reference_key), INDEX(borrower,status),INDEX(merchant),INDEX(status,next_due)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_bank_loan_payments (
 id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, loan_id CHAR(36) NOT NULL,
 reference_key VARCHAR(128) NOT NULL, principal BIGINT NOT NULL, interest BIGINT NOT NULL,
 issued BIGINT NOT NULL, UNIQUE KEY payment(loan_id,reference_key)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_bank_interest (
 account_id INT UNSIGNED PRIMARY KEY, period_end BIGINT NOT NULL, carry BIGINT NOT NULL
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_bank_recipients (
 character_id INT UNSIGNED NOT NULL, account_id INT UNSIGNED NOT NULL,
 label VARCHAR(64) NOT NULL, PRIMARY KEY(character_id,account_id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS ewe_loan_account_changes (
 id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, loan_id CHAR(36) NOT NULL,
 actor INT UNSIGNED NOT NULL, previous_account INT UNSIGNED NOT NULL,
 new_account INT UNSIGNED NOT NULL, created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
 INDEX(loan_id)
) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS ewe_loan_payment_details (
 payment_id BIGINT UNSIGNED PRIMARY KEY, source_account INT UNSIGNED NOT NULL,
 actor INT UNSIGNED NOT NULL, automatic TINYINT NOT NULL, remaining BIGINT NOT NULL,
 FOREIGN KEY(payment_id) REFERENCES ewe_bank_loan_payments(id)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS ewe_loan_interest (
 loan_id CHAR(36) NOT NULL, period_start BIGINT NOT NULL, period_end BIGINT NOT NULL,
 principal BIGINT NOT NULL, rate INT NOT NULL, amount BIGINT NOT NULL, posted_at BIGINT NOT NULL,
 PRIMARY KEY (loan_id,period_end),
 FOREIGN KEY (loan_id) REFERENCES ewe_bank_loans(id)
) ENGINE=InnoDB;
