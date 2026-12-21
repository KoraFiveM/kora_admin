KoraAdminSchema = {
    {
        name = 'admin_logs',
        collate = 'utf8mb4_unicode_ci',
        columns = {
            { name = 'id', type = 'int', unsigned = true, auto_increment = true },
            { name = 'action', type = 'varchar(50)' },
            { name = 'actor_license', type = 'varchar(60)', null = true, default = Kora.sql.NULL },
            { name = 'actor_name', type = 'varchar(100)', default = 'console' },
            { name = 'target_citizenid', type = 'varchar(50)', null = true, default = Kora.sql.NULL },
            { name = 'target_license', type = 'varchar(60)', null = true, default = Kora.sql.NULL },
            { name = 'target_name', type = 'varchar(100)', null = true, default = Kora.sql.NULL },
            { name = 'details', type = 'longtext', null = true, default = Kora.sql.NULL },
            { name = 'created_at', type = 'timestamp', default = { raw = 'CURRENT_TIMESTAMP' } },
        },
        primary = { 'id' },
        indexes = {
            { name = 'idx_admin_logs_action', columns = { 'action' } },
            { name = 'idx_admin_logs_actor', columns = { 'actor_license' } },
            { name = 'idx_admin_logs_target', columns = { 'target_citizenid' } },
            { name = 'idx_admin_logs_created', columns = { 'created_at' } },
        },
    },
    {
        name = 'admin_reports',
        collate = 'utf8mb4_unicode_ci',
        columns = {
            { name = 'id', type = 'int', unsigned = true, auto_increment = true },
            { name = 'type', type = 'varchar(32)' },
            { name = 'status', type = 'varchar(16)', default = 'open' },
            { name = 'reporter_source', type = 'int', null = true, default = Kora.sql.NULL },
            { name = 'reporter_citizenid', type = 'varchar(50)', null = true, default = Kora.sql.NULL },
            { name = 'reporter_license', type = 'varchar(60)', null = true, default = Kora.sql.NULL },
            { name = 'reporter_name', type = 'varchar(100)' },
            { name = 'message', type = 'text' },
            { name = 'claimed_by_license', type = 'varchar(60)', null = true, default = Kora.sql.NULL },
            { name = 'claimed_by_name', type = 'varchar(100)', null = true, default = Kora.sql.NULL },
            { name = 'resolution', type = 'text', null = true, default = Kora.sql.NULL },
            { name = 'created_at', type = 'timestamp', default = { raw = 'CURRENT_TIMESTAMP' } },
            {
                name = 'updated_at',
                type = 'timestamp',
                default = { raw = 'CURRENT_TIMESTAMP' },
                on_update = 'CURRENT_TIMESTAMP',
            },
            { name = 'closed_at', type = 'timestamp', null = true, default = Kora.sql.NULL },
        },
        primary = { 'id' },
        indexes = {
            { name = 'idx_admin_reports_status', columns = { 'status', 'updated_at' } },
            { name = 'idx_admin_reports_type', columns = { 'type', 'updated_at' } },
            { name = 'idx_admin_reports_reporter', columns = { 'reporter_license', 'updated_at' } },
        },
    },
    {
        name = 'admin_report_messages',
        collate = 'utf8mb4_unicode_ci',
        columns = {
            { name = 'id', type = 'int', unsigned = true, auto_increment = true },
            { name = 'report_id', type = 'int', unsigned = true },
            { name = 'author_license', type = 'varchar(60)', null = true, default = Kora.sql.NULL },
            { name = 'author_name', type = 'varchar(100)' },
            { name = 'author_role', type = 'varchar(16)' },
            { name = 'message', type = 'text' },
            { name = 'created_at', type = 'timestamp', default = { raw = 'CURRENT_TIMESTAMP' } },
        },
        primary = { 'id' },
        indexes = {
            { name = 'idx_admin_report_messages_report', columns = { 'report_id', 'created_at' } },
        },
        foreign = {
            {
                name = 'fk_admin_report_messages_report',
                columns = { 'report_id' },
                ref_table = 'admin_reports',
                ref_columns = { 'id' },
                on_delete = 'CASCADE',
            },
        },
    },
    -- Read markers for the report chat's unread counts: the newest message id each reader
    -- (reporter or staff member, by licence) has seen on each report. New table only; the
    -- existing report tables are not altered. `delivered_message_id` is the newest message
    -- that reached the reader's client (NULL = nothing yet); it drives the sent/delivered/seen
    -- ticks. Staff delivery is recorded once per report under the '@staff' pseudo reader.
    {
        name = 'admin_report_reads',
        collate = 'utf8mb4_unicode_ci',
        columns = {
            { name = 'report_id', type = 'int', unsigned = true },
            { name = 'reader_license', type = 'varchar(60)' },
            { name = 'last_message_id', type = 'int', unsigned = true, default = 0 },
            { name = 'delivered_message_id', type = 'int', unsigned = true, null = true, default = Kora.sql.NULL },
            {
                name = 'updated_at',
                type = 'timestamp',
                default = { raw = 'CURRENT_TIMESTAMP' },
                on_update = 'CURRENT_TIMESTAMP',
            },
        },
        primary = { 'report_id', 'reader_license' },
        foreign = {
            {
                name = 'fk_admin_report_reads_report',
                columns = { 'report_id' },
                ref_table = 'admin_reports',
                ref_columns = { 'id' },
                on_delete = 'CASCADE',
            },
        },
    },
}
