#!/bin/bash
# ============================================================
# TaskScheduler 测试脚本
# 用于演示和测试 SQLite 任务调度功能
# ============================================================

set -e

DB_FILE="task_scheduler.db"
SQL_FILE="task_scheduler.sql"

echo "============================================================"
echo "TaskScheduler - SQLite 定时任务管理表测试"
echo "============================================================"
echo ""

# 清理旧的数据库文件
if [ -f "$DB_FILE" ]; then
    rm "$DB_FILE"
    echo "已清理旧的数据库文件"
fi

# 创建数据库并执行 SQL
echo "正在初始化数据库..."
sqlite3 "$DB_FILE" < "$SQL_FILE"

echo ""
echo "============================================================"
echo "1. 查看所有任务"
echo "============================================================"
sqlite3 -header -column "$DB_FILE" "SELECT task_id, task_name, task_type, status, priority, scheduled_at FROM task_scheduler ORDER BY task_id;"

echo ""
echo "============================================================"
echo "2. 查看运行中的任务及其运行时长"
echo "============================================================"
sqlite3 -header -column "$DB_FILE" "
SELECT
    task_id,
    task_name,
    status,
    started_at,
    timeout_seconds,
    CAST((julianday('now') - julianday(started_at)) * 86400 AS INTEGER) as elapsed_seconds,
    CASE
        WHEN CAST((julianday('now') - julianday(started_at)) * 86400 AS INTEGER) > timeout_seconds
        THEN 'YES'
        ELSE 'NO'
    END as is_timeout
FROM task_scheduler
WHERE status = 'running';"

echo ""
echo "============================================================"
echo "3. 查看超时任务（执行时间超过 timeout_seconds）"
echo "============================================================"
sqlite3 -header -column "$DB_FILE" "
SELECT
    task_id,
    task_name,
    task_type,
    started_at,
    timeout_seconds,
    CAST((julianday('now') - julianday(started_at)) * 86400 AS INTEGER) as elapsed_seconds
FROM task_scheduler
WHERE status = 'running'
  AND started_at IS NOT NULL
  AND (julianday('now') - julianday(started_at)) * 86400 > timeout_seconds;"

echo ""
echo "============================================================"
echo "4. 执行超时任务取消操作"
echo "============================================================"

# 先记录要取消的任务数量
CANCEL_COUNT=$(sqlite3 "$DB_FILE" "
SELECT COUNT(*) FROM task_scheduler
WHERE status = 'running'
  AND started_at IS NOT NULL
  AND (julianday('now') - julianday(started_at)) * 86400 > timeout_seconds;")

echo "发现 $CANCEL_COUNT 个超时任务，正在取消..."

# 添加日志
sqlite3 "$DB_FILE" "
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
WHERE status = 'running'
  AND started_at IS NOT NULL
  AND (julianday('now') - julianday(started_at)) * 86400 > timeout_seconds;"

# 更新状态
sqlite3 "$DB_FILE" "
UPDATE task_scheduler
SET
    status = 'cancelled',
    completed_at = datetime('now'),
    error_message = '任务执行超时，已被系统自动取消',
    updated_at = datetime('now')
WHERE status = 'running'
  AND started_at IS NOT NULL
  AND (julianday('now') - julianday(started_at)) * 86400 > timeout_seconds;"

echo "已取消 $CANCEL_COUNT 个超时任务"

echo ""
echo "============================================================"
echo "5. 查看任务状态统计"
echo "============================================================"
sqlite3 -header -column "$DB_FILE" "
SELECT
    status,
    COUNT(*) as count
FROM task_scheduler
GROUP BY status
ORDER BY count DESC;"

echo ""
echo "============================================================"
echo "6. 查看最近日志"
echo "============================================================"
sqlite3 -header -column "$DB_FILE" "SELECT log_id, task_id, log_level, message, created_at FROM task_logs ORDER BY log_id DESC LIMIT 10;"

echo ""
echo "============================================================"
echo "7. 查看任务概览视图"
echo "============================================================"
sqlite3 -header -column "$DB_FILE" "SELECT * FROM v_task_overview ORDER BY task_id;"

echo ""
echo "============================================================"
echo "测试完成！"
echo "数据库文件: $DB_FILE"
echo "============================================================"
echo ""
echo "常用查询命令："
echo "  # 查看待执行任务"
echo "  sqlite3 $DB_FILE \"SELECT * FROM task_scheduler WHERE status = 'pending' ORDER BY priority DESC;\""
echo ""
echo "  # 查看运行中任务"
echo "  sqlite3 $DB_FILE \"SELECT * FROM v_task_overview WHERE status = 'running';\""
echo ""
echo "  # 查看任务日志"
echo "  sqlite3 $DB_FILE \"SELECT * FROM v_recent_logs LIMIT 20;\""
echo ""
echo "  # 注册新任务"
echo "  sqlite3 $DB_FILE \"INSERT INTO task_scheduler (task_name, task_type, status, priority, scheduled_at, timeout_seconds) VALUES ('新任务', 'test', 'pending', 5, datetime('now', '+1 hour'), 300);\""
