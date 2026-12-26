USE Transactra;
GO

-- Q-R03 reads completed transfers in a reporting date range.
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.transfers') AND name='IX_transfers_completedAt_reporting')
    CREATE INDEX IX_transfers_completedAt_reporting ON dbo.transfers(completedAt) INCLUDE (amount,status);
GO
