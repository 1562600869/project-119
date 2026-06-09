-- ============================================================
-- TaskScheduler - SQLite 定时任务管理表实现
-- 功能：任务注册、状态查询、超时取消、日志记录
-- ============================================================

-- ============================================================
-- 1. DDL - 创建表结构
-- ============================================================

-- 任务主表：存储定时任务信息
CREATE TABLE IF NOT EXISTS task_scheduler (
    task_id         INTEGER PRIMARY KEY AUTOINCREMENT,
    task_name       TEXT NOT NULL,                          -- 任务名称
    task_type       TEXT NOT NULL DEFAULT 'default',        -- 任务类型
    status          TEXT NOT NULL DEFAULT 'pending',        -- 状态: pending/running/completed/cancelled/failed
    priority        INTEGER NOT NULL DEFAULT 0,             -- 优先级（数字越大优先级越高）
    scheduled_at    TEXT NOT NULL,                          -- 计划执行时间 (ISO8601 格式)
    started_at      TEXT,                                   -- 实际开始执行时间
    completed_at    TEXT,                                   -- 完成时间
    timeout_seconds INTEGER NOT NULL DEFAULT 3600,          -- 超时时间（秒）
    retry_count     INTEGER NOT NULL DEFAULT 0,             -- 重试次数
    max_retries     INTEGER NOT NULL DEFAULT 3,             -- 最大重试次数
    payload         TEXT,                                   -- 任务参数 (JSON 格式)
    error_message   TEXT,                                   -- 错误信息
    created_at      TEXT NOT NULL DEFAULT (datetime('now')),
    updated_at      TEXT NOT NULL DEFAULT (datetime('now'))
);

-- 任务执行日志表
CREATE TABLE IF NOT EXISTS task_logs (
    log_id          INTEGER PRIMARY KEY AUTOINCREMENT,
    task_id         INTEGER NOT NULL,
    log_level       TEXT NOT NULL DEFAULT 'info',           -- 日志级别: debug/info/warn/error
    message         TEXT NOT NULL,                          -- 日志内容
    metadata        TEXT,                                   -- 额外元数据 (JSON)
    created_at      TEXT NOT NULL DEFAULT (datetime('now')),
    FOREIGN KEY (task_id) REFERENCES task_scheduler(task_id) ON DELETE CASCADE
);

-- 为常用查询创建索引
CREATE INDEX IF NOT EXISTS idx_task_status ON task_scheduler(status);
CREATE INDEX IF NOT EXISTS idx_task_scheduled_at ON task_scheduler(scheduled_at);
CREATE INDEX IF NOT EXISTS idx_task_status_scheduled ON task_scheduler(status, scheduled_at);
CREATE INDEX IF NOT EXISTS idx_task_logs_task_id ON task_logs(task_id);
CREATE INDEX IF NOT EXISTS idx_task_logs_created_at ON task_logs(created_at);

-- ============================================================
-- 2. 插入示例数据
-- ============================================================

-- 插入待执行任务
INSERT INTO task_scheduler (task_name, task_type, status, priority, scheduled_at, timeout_seconds, payload)
VALUES
    ('数据备份', 'backup', 'pending', 10, datetime('now', '+5 minutes'), 1800, '{"target": "/data/backup", "compress": true}'),
    ('发送日报', 'notification', 'pending', 5, datetime('now', '+10 minutes'), 300, '{"recipients": ["admin@example.com"], "template": "daily_report"}'),
    ('清理临时文件', 'maintenance', 'pending', 3, datetime('now', '+30 minutes'), 600, '{"path": "/tmp", "older_than_days": 7}'),
    ('生成统计报表', 'report', 'pending', 8, datetime('now', '+1 hour'), 3600, '{"report_type": "weekly", "format": "pdf"}'),
    ('同步用户数据', 'sync', 'pending', 7, datetime('now', '+15 minutes'), 900, '{"source": "api", "batch_size": 1000}');

-- 插入正在执行的任务
INSERT INTO task_scheduler (task_name, task_type, status, priority, scheduled_at, started_at, timeout_seconds, payload)
VALUES
    ('处理订单队列', 'queue', 'running', 9, datetime('now', '-5 minutes'), datetime('now', '-5 minutes'), 1800, '{"queue": "orders", "workers": 4}'),
    ('实时日志分析', 'analytics', 'running', 6, datetime('now', '-10 minutes'), datetime('now', '-10 minutes'), 600, '{"stream": "access_log", "window": "5m"}');

-- 插入已完成任务
INSERT INTO task_scheduler (task_name, task_type, status, priority, scheduled_at, started_at, completed_at, payload)
VALUES
    ('数据库优化', 'maintenance', 'completed', 10, datetime('now', '-2 hours'), datetime('now', '-2 hours'), datetime('now', '-1 hour'), '{"operation": "vacuum", "tables": ["users", "orders"]}'),
    ('发送周报', 'notification', 'completed', 5, datetime('now', '-1 day'), datetime('now', '-1 day'), datetime('now', '-23 hours'), '{"recipients": ["team@example.com"], "template": "weekly_report"}');

-- 插入已过期的任务（用于测试超时取消）
INSERT INTO task_scheduler (task_name, task_type, status, priority, scheduled_at, started_at, timeout_seconds, payload)
VALUES
    ('过期任务-数据处理', 'processing', 'running', 5, datetime('now', '-2 hours'), datetime('now', '-2 hours'), 600, '{"type": "expired_test"}'),
    ('过期任务-文件上传', 'upload', 'running', 3, datetime('now', '-1 hour'), datetime('now', '-1 hour'), 300, '{"file": "large_file.zip"}'),
    ('过期任务-API调用', 'api_call', 'running', 7, datetime('now', '-30 minutes'), datetime('now', '-30 minutes'), 120, '{"endpoint": "/api/slow"}');

-- 插入示例日志
INSERT INTO task_logs (task_id, log_level, message, metadata)
VALUES
    (6, 'info', '任务开始执行', '{"worker_count": 4}'),
    (6, 'info', '已处理 150 条订单', '{"processed": 150}'),
    (6, 'warn', '队列积压，当前等待: 500', '{"pending": 500}'),
    (7, 'info', '日志分析启动', '{"stream": "access_log"}'),
    (8, 'info', '数据库优化完成', '{"duration_seconds": 3600}'),
    (10, 'error', '任务超时', '{"timeout_seconds": 600, "elapsed": 7200}'),
    (11, 'error', '任务超时', '{"timeout_seconds": 300, "elapsed": 3600}'),
    (12, 'error', '任务超时', '{"timeout_seconds": 120, "elapsed": 1800}');

-- ============================================================
-- 3. 常用查询
-- ============================================================

-- 3.1 查询所有待执行任务（按优先级排序）
-- SELECT * FROM task_scheduler WHERE status = 'pending' ORDER BY priority DESC, scheduled_at ASC;

-- 3.2 查询正在执行的任务
-- SELECT * FROM task_scheduler WHERE status = 'running' ORDER BY started_at;

-- 3.3 查询到期的待执行任务（计划执行时间已过）
-- SELECT * FROM task_scheduler
-- WHERE status = 'pending'
--   AND scheduled_at <= datetime('now')
-- ORDER BY priority DESC;

-- 3.4 查询任务执行统计
-- SELECT
--     status,
--     COUNT(*) as count,
--     AVG(strftime('%s', completed_at) - strftime('%s', started_at)) as avg_duration_seconds
-- FROM task_scheduler
-- GROUP BY status;

-- ============================================================
-- 4. 查询过期任务并标记取消
-- ============================================================

-- 4.1 查询超时的运行中任务
-- 判断标准：status='running' 且 (当前时间 - 开始时间) > timeout_seconds
SELECT
    task_id,
    task_name,
    task_type,
    started_at,
    timeout_seconds,
    CAST((julianday('now') - julianday(started_at)) * 86400 AS INTEGER) as elapsed_seconds,
    timeout_seconds - CAST((julianday('now') - julianday(started_at)) * 86400 AS INTEGER) as remaining_seconds
FROM task_scheduler
WHERE status = 'running'
  AND started_at IS NOT NULL
  AND (julianday('now') - julianday(started_at)) * 86400 > timeout_seconds;

-- 4.2 将超时任务标记为已取消，并记录错误信息
UPDATE task_scheduler
SET
    status = 'cancelled',
    completed_at = datetime('now'),
    error_message = '任务执行超时，已被系统自动取消',
    updated_at = datetime('now')
WHERE status = 'running'
  AND started_at IS NOT NULL
  AND (julianday('now') - julianday(started_at)) * 86400 > timeout_seconds;

-- 4.3 为被取消的任务添加日志记录
INSERT INTO task_logs (task_id, log_level, message, metadata)
SELECT
    task_id,
    'error',
    '任务因超时被系统自动取消',
    json_object(
        'timeout_seconds', timeout_seconds,
        'elapsed_seconds', CAST((julianday('now') - julianday(started_at)) * 86400 AS INTEGER),
        'cancelled_at', datetime('now')
    )
FROM task_scheduler
WHERE status = 'cancelled'
  AND error_message = '任务执行超时，已被系统自动取消'
  AND task_id NOT IN (
      SELECT DISTINCT task_id FROM task_logs
      WHERE message = '任务因超时被系统自动取消'
  );

-- ============================================================
-- 5. 边界情况处理
-- ============================================================

-- 5.1 安全创建表（如果表已存在则跳过）
-- 上面的 CREATE TABLE IF NOT EXISTS 已经处理了这个情况

-- 5.2 注册新任务（带重复检查）
-- 使用 INSERT OR IGNORE 防止重复插入（需要在 task_name 上添加唯一约束）
-- 或者使用 REPLACE INTO 更新已存在的任务

-- 示例：安全插入任务（如果任务名已存在且状态为 pending，则跳过）
INSERT INTO task_scheduler (task_name, task_type, status, priority, scheduled_at, timeout_seconds, payload)
SELECT '数据备份', 'backup', 'pending', 10, datetime('now', '+5 minutes'), 1800, '{"target": "/data/backup"}'
WHERE NOT EXISTS (
    SELECT 1 FROM task_scheduler
    WHERE task_name = '数据备份' AND status = 'pending'
);

-- 5.3 清理过期日志（保留最近30天的日志）
DELETE FROM task_logs
WHERE created_at < datetime('now', '-30 days');

-- 5.4 清理已完成/已取消超过90天的任务记录
DELETE FROM task_scheduler
WHERE status IN ('completed', 'cancelled')
  AND completed_at < datetime('now', '-90 days');

-- 5.5 重置卡住的任务（长时间处于 pending 但从未执行）
UPDATE task_scheduler
SET
    status = 'cancelled',
    error_message = '任务长时间未执行，已被系统取消',
    completed_at = datetime('now'),
    updated_at = datetime('now')
WHERE status = 'pending'
  AND scheduled_at < datetime('now', '-7 days');

-- 5.6 失败任务重试（如果重试次数未超过最大值）
UPDATE task_scheduler
SET
    status = 'pending',
    retry_count = retry_count + 1,
    started_at = NULL,
    completed_at = NULL,
    error_message = NULL,
    scheduled_at = datetime('now', '+5 minutes'),
    updated_at = datetime('now')
WHERE status = 'failed'
  AND retry_count < max_retries;

-- ============================================================
-- 6. 实用视图
-- ============================================================

-- 6.1 任务概览视图
CREATE VIEW IF NOT EXISTS v_task_overview AS
SELECT
    task_id,
    task_name,
    task_type,
    status,
    priority,
    scheduled_at,
    CASE
        WHEN status = 'running' AND started_at IS NOT NULL THEN
            CAST((julianday('now') - julianday(started_at)) * 86400 AS INTEGER)
        ELSE NULL
    END as elapsed_seconds,
    timeout_seconds,
    CASE
        WHEN status = 'running' AND started_at IS NOT NULL THEN
            MAX(0, timeout_seconds - CAST((julianday('now') - julianday(started_at)) * 86400 AS INTEGER))
        ELSE NULL
    END as remaining_seconds,
    retry_count,
    max_retries,
    created_at,
    updated_at
FROM task_scheduler;

-- 6.2 任务统计视图
CREATE VIEW IF NOT EXISTS v_task_stats AS
SELECT
    task_type,
    status,
    COUNT(*) as task_count,
    SUM(CASE WHEN status = 'completed' THEN 1 ELSE 0 END) as completed_count,
    SUM(CASE WHEN status = 'cancelled' THEN 1 ELSE 0 END) as cancelled_count,
    SUM(CASE WHEN status = 'failed' THEN 1 ELSE 0 END) as failed_count
FROM task_scheduler
GROUP BY task_type, status;

-- 6.3 最近任务日志视图
CREATE VIEW IF NOT EXISTS v_recent_logs AS
SELECT
    tl.log_id,
    ts.task_name,
    ts.task_type,
    tl.log_level,
    tl.message,
    tl.metadata,
    tl.created_at
FROM task_logs tl
JOIN task_scheduler ts ON tl.task_id = ts.task_id
ORDER BY tl.created_at DESC
LIMIT 100;

-- ============================================================
-- 7. 测试查询（验证数据）
-- ============================================================

-- 查看所有任务
SELECT task_id, task_name, task_type, status, priority, scheduled_at FROM task_scheduler ORDER BY task_id;

-- 查看任务日志
SELECT * FROM task_logs ORDER BY log_id;

-- 查看任务概览
SELECT * FROM v_task_overview WHERE status = 'running';

-- 查看任务统计
SELECT * FROM v_task_stats;
