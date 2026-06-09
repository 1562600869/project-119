-- ============================================================
-- TaskScheduler - SQLite 定时任务管理系统
-- 支持：任务注册、状态查询、超时取消、日志记录
-- 用法：sqlite3 task_scheduler.db < task_scheduler.sql
-- ============================================================

PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;

-- ============================================================
-- 1. DDL - 建表（IF NOT EXISTS 处理表已存在的边界情况）
-- ============================================================

-- 任务主表
CREATE TABLE IF NOT EXISTS tasks (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    task_name       TEXT    NOT NULL,                        -- 任务名称
    task_type       TEXT    NOT NULL DEFAULT 'once',         -- 任务类型: once(单次), recurring(周期)
    cron_expr       TEXT,                                    -- cron 表达式（周期任务使用）
    status          TEXT    NOT NULL DEFAULT 'pending',      -- 状态: pending / running / completed / cancelled / failed
    priority        INTEGER NOT NULL DEFAULT 0,              -- 优先级（数值越大越高）
    payload         TEXT,                                    -- 任务载荷 (JSON)
    timeout_seconds INTEGER NOT NULL DEFAULT 3600,           -- 超时时间（秒），默认1小时
    max_retries     INTEGER NOT NULL DEFAULT 0,              -- 最大重试次数
    retry_count     INTEGER NOT NULL DEFAULT 0,              -- 已重试次数
    scheduled_at    TEXT    NOT NULL DEFAULT (datetime('now')),  -- 计划执行时间
    started_at      TEXT,                                    -- 实际开始时间
    finished_at     TEXT,                                    -- 完成时间
    created_at      TEXT    NOT NULL DEFAULT (datetime('now')),  -- 创建时间
    updated_at      TEXT    NOT NULL DEFAULT (datetime('now')),  -- 最后更新时间

    CHECK (status IN ('pending', 'running', 'completed', 'cancelled', 'failed')),
    CHECK (task_type IN ('once', 'recurring')),
    CHECK (timeout_seconds > 0),
    CHECK (max_retries >= 0),
    CHECK (retry_count >= 0)
);

-- 任务日志表
CREATE TABLE IF NOT EXISTS task_logs (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    task_id     INTEGER NOT NULL,
    action      TEXT    NOT NULL,                            -- 操作: registered / started / completed / cancelled / failed / timeout_cancelled / retried
    message     TEXT,                                        -- 日志消息
    created_at  TEXT    NOT NULL DEFAULT (datetime('now')),  -- 日志时间
    FOREIGN KEY (task_id) REFERENCES tasks(id) ON DELETE CASCADE
);

-- 索引：加速常用查询
CREATE INDEX IF NOT EXISTS idx_tasks_status       ON tasks(status);
CREATE INDEX IF NOT EXISTS idx_tasks_scheduled_at ON tasks(scheduled_at);
CREATE INDEX IF NOT EXISTS idx_tasks_status_time  ON tasks(status, started_at);
CREATE INDEX IF NOT EXISTS idx_task_logs_task_id  ON task_logs(task_id);

-- ============================================================
-- 2. 触发器 - 自动更新 updated_at 和记录日志
-- ============================================================

-- 更新 tasks 时自动刷新 updated_at
CREATE TRIGGER IF NOT EXISTS trg_tasks_updated_at
AFTER UPDATE ON tasks
FOR EACH ROW
BEGIN
    UPDATE tasks SET updated_at = datetime('now') WHERE id = NEW.id;
END;

-- 插入新任务时自动记录注册日志
CREATE TRIGGER IF NOT EXISTS trg_tasks_registered
AFTER INSERT ON tasks
FOR EACH ROW
BEGIN
    INSERT INTO task_logs(task_id, action, message)
    VALUES (NEW.id, 'registered', '任务已注册: ' || NEW.task_name);
END;

-- 任务状态变更时自动记录日志
CREATE TRIGGER IF NOT EXISTS trg_tasks_status_changed
AFTER UPDATE OF status ON tasks
FOR EACH ROW
WHEN OLD.status <> NEW.status
BEGIN
    INSERT INTO task_logs(task_id, action, message)
    VALUES (
        NEW.id,
        CASE NEW.status
            WHEN 'running'   THEN 'started'
            WHEN 'completed' THEN 'completed'
            WHEN 'cancelled' THEN 'cancelled'
            WHEN 'failed'    THEN 'failed'
            ELSE NEW.status
        END,
        '状态变更: ' || OLD.status || ' -> ' || NEW.status
    );
END;

-- ============================================================
-- 3. 插入示例数据
-- ============================================================

INSERT INTO tasks (task_name, task_type, cron_expr, status, priority, payload, timeout_seconds, max_retries, scheduled_at)
VALUES
    -- 正常等待中的任务
    ('数据备份',       'recurring', '0 2 * * *',  'pending',  5,  '{"target": "db_backup"}',         7200, 3, datetime('now', '+1 hour')),
    ('发送日报邮件',   'recurring', '0 9 * * 1-5', 'pending', 3,  '{"template": "daily_report"}',    1800, 1, datetime('now', '+2 hours')),

    -- 正在运行的任务（已超时 - started_at 在很久之前）
    ('数据同步',       'once',      NULL,          'running',  4,  '{"source": "api_v2"}',            3600, 2, datetime('now', '-3 hours')),
    ('生成月度报表',   'once',      NULL,          'running',  2,  '{"month": "2026-05"}',            1800, 0, datetime('now', '-2 hours')),

    -- 正在运行的任务（未超时）
    ('实时索引更新',   'recurring', '*/5 * * * *', 'running',  1,  '{"index": "search_v3"}',          600,  0, datetime('now', '-3 minutes')),

    -- 已完成的任务
    ('系统健康检查',   'recurring', '*/10 * * * *','completed', 0, '{"check": "all"}',                300,  0, datetime('now', '-1 hour')),

    -- 已失败的任务
    ('外部API调用',    'once',      NULL,          'failed',    3, '{"url": "https://api.example.com"}', 120, 3, datetime('now', '-5 hours'));

-- 补充设置运行中任务的 started_at
UPDATE tasks SET started_at = datetime('now', '-4 hours')  WHERE task_name = '数据同步';
UPDATE tasks SET started_at = datetime('now', '-2 hours')  WHERE task_name = '生成月度报表';
UPDATE tasks SET started_at = datetime('now', '-3 minutes') WHERE task_name = '实时索引更新';
UPDATE tasks SET started_at = datetime('now', '-1 hour'),
                 finished_at = datetime('now', '-55 minutes') WHERE task_name = '系统健康检查';
UPDATE tasks SET started_at = datetime('now', '-5 hours'),
                 finished_at = datetime('now', '-4 hours'),
                 retry_count = 3 WHERE task_name = '外部API调用';

-- ============================================================
-- 4. 任务注册（封装为可复用的 INSERT 模板）
-- ============================================================

-- 注册单次任务示例：
-- INSERT INTO tasks (task_name, task_type, payload, timeout_seconds, max_retries, scheduled_at)
-- VALUES ('新任务名称', 'once', '{"key": "value"}', 3600, 2, datetime('now', '+30 minutes'));

-- 注册周期任务示例：
-- INSERT INTO tasks (task_name, task_type, cron_expr, payload, timeout_seconds, max_retries, scheduled_at)
-- VALUES ('周期任务', 'recurring', '0 */6 * * *', '{"key": "value"}', 7200, 3, datetime('now'));

-- ============================================================
-- 5. 状态查询
-- ============================================================

-- 5.1 查询所有任务概览
SELECT '=== 所有任务概览 ===' AS section;
SELECT id, task_name, status, priority, scheduled_at, started_at, finished_at
FROM tasks
ORDER BY priority DESC, scheduled_at ASC;

-- 5.2 按状态统计任务数量
SELECT '=== 任务状态统计 ===' AS section;
SELECT status, COUNT(*) AS count
FROM tasks
GROUP BY status
ORDER BY count DESC;

-- 5.3 查询等待执行的任务（按优先级排序）
SELECT '=== 等待中的任务（按优先级）===' AS section;
SELECT id, task_name, priority, scheduled_at, timeout_seconds
FROM tasks
WHERE status = 'pending'
ORDER BY priority DESC, scheduled_at ASC;

-- 5.4 查询正在运行的任务及其运行时长
SELECT '=== 运行中的任务 ===' AS section;
SELECT
    id,
    task_name,
    started_at,
    timeout_seconds,
    CAST((julianday('now') - julianday(started_at)) * 86400 AS INTEGER) AS running_seconds,
    CASE
        WHEN (julianday('now') - julianday(started_at)) * 86400 > timeout_seconds
        THEN 'TIMEOUT'
        ELSE 'OK'
    END AS timeout_status
FROM tasks
WHERE status = 'running'
ORDER BY running_seconds DESC;

-- ============================================================
-- 6. 查询过期任务并标记取消（核心功能）
-- ============================================================

-- 6.1 先查看哪些任务已超时（预览，不修改数据）
SELECT '=== 已超时的运行中任务（预览）===' AS section;
SELECT
    id,
    task_name,
    started_at,
    timeout_seconds,
    CAST((julianday('now') - julianday(started_at)) * 86400 AS INTEGER) AS elapsed_seconds,
    CAST((julianday('now') - julianday(started_at)) * 86400 AS INTEGER) - timeout_seconds AS overtime_seconds
FROM tasks
WHERE status = 'running'
  AND started_at IS NOT NULL
  AND (julianday('now') - julianday(started_at)) * 86400 > timeout_seconds;

-- 6.2 将超时任务标记为 cancelled，并记录完成时间
--     触发器会自动写入 task_logs
UPDATE tasks
SET status      = 'cancelled',
    finished_at = datetime('now')
WHERE status = 'running'
  AND started_at IS NOT NULL
  AND (julianday('now') - julianday(started_at)) * 86400 > timeout_seconds;

-- 6.3 为超时取消的任务补充一条详细的超时日志
INSERT INTO task_logs (task_id, action, message)
SELECT
    id,
    'timeout_cancelled',
    '任务超时自动取消，已运行 '
        || CAST((julianday('now') - julianday(started_at)) * 86400 AS INTEGER)
        || ' 秒，超时阈值 '
        || timeout_seconds
        || ' 秒'
FROM tasks
WHERE status = 'cancelled'
  AND finished_at = datetime('now');

-- ============================================================
-- 7. 查看超时取消后的结果
-- ============================================================

SELECT '=== 超时取消后 - 任务状态 ===' AS section;
SELECT id, task_name, status, started_at, finished_at
FROM tasks
WHERE status = 'cancelled'
ORDER BY finished_at DESC;

-- 查看完整的操作日志
SELECT '=== 完整操作日志 ===' AS section;
SELECT
    tl.id       AS log_id,
    tl.task_id,
    t.task_name,
    tl.action,
    tl.message,
    tl.created_at
FROM task_logs tl
JOIN tasks t ON t.id = tl.task_id
ORDER BY tl.created_at ASC;

-- ============================================================
-- 8. 边界情况处理
-- ============================================================

-- 8.1 安全查询：先检查表是否存在再操作
--     SQLite 中可通过 sqlite_master 检测表是否存在
SELECT '=== 表存在性检查 ===' AS section;
SELECT
    name AS table_name,
    CASE WHEN name IS NOT NULL THEN 'EXISTS' ELSE 'NOT_FOUND' END AS status
FROM sqlite_master
WHERE type = 'table' AND name IN ('tasks', 'task_logs')
ORDER BY name;

-- 8.2 防止重复注册同名任务（查询是否已存在同名 pending/running 的任务）
-- INSERT INTO tasks (task_name, task_type, payload, timeout_seconds, scheduled_at)
-- SELECT '新任务', 'once', '{}', 3600, datetime('now')
-- WHERE NOT EXISTS (
--     SELECT 1 FROM tasks
--     WHERE task_name = '新任务'
--       AND status IN ('pending', 'running')
-- );

-- 8.3 安全删除已完成/失败/取消超过30天的历史任务
-- DELETE FROM tasks
-- WHERE status IN ('completed', 'failed', 'cancelled')
--   AND finished_at < datetime('now', '-30 days');
