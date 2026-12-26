-- =====================================================================
-- Training dataset 5/5: the personas administrators can practise as (audited).
-- =====================================================================
INSERT INTO training_personas(userId, label) VALUES
    (1, 'Administrator'), (2, 'Operations officer'), (5, 'Compliance analyst'),
    (7, 'Administrator and compliance analyst'), (9, 'Customer with accounts (Mona)'),
    (43, 'Customer with a submitted application'), (45, 'Customer with a returned application'),
    (49, 'New customer, no application yet')
ON DUPLICATE KEY UPDATE label = VALUES(label);
