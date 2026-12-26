-- Each organization runs its sandbox in one currency, chosen at sign-up (EGP by default).
-- The provisioner sets the column defaults for that organization; these checks accept any ISO 4217 code.
ALTER TABLE accounts DROP CHECK CK_accounts_currency;
ALTER TABLE accounts ADD CONSTRAINT CK_accounts_currency CHECK (currency REGEXP '^[A-Z]{3}$');
ALTER TABLE transfers DROP CHECK CK_transfers_currency;
ALTER TABLE transfers ADD CONSTRAINT CK_transfers_currency CHECK (currency REGEXP '^[A-Z]{3}$');
