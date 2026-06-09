# TaskScheduler - SQLite 定时任务管理表

基于 SQLite 实现的轻量级定时任务管理系统，支持任务注册、状态查询、超时取消和日志记录。

## 功能特性

- ✅ **任务注册**：支持插入新任务，设置优先级、超时时间、执行计划等
- ✅ **状态管理**：任务状态包括 pending、running、completed、cancelled、failed
- ✅ **超时检测**：自动检测并取消超时任务
- ✅ **日志记录**：完整的任务执行日志，支持多级别日志
- ✅ **重试机制**：失败任务可配置自动重试次数
- ✅ **视图查询**：提供任务概览、统计、日志等实用视图
- ✅ **边界处理**：处理表不存在、重复插入、数据清理等场景

## 文件结构

```
qwen/
├── task_scheduler.sql      # 主 SQL 文件（DDL + 示例数据 + 查询）
├── test_scheduler.sh       # 测试脚本
├── task_scheduler.db       # 生成的 SQLite 数据库文件
└── README.md              # 本文档
```

## 快速开始

### 1. 运行测试脚本

```bash
chmod +x test_scheduler.sh
./test_scheduler.sh
```

这将：
- 创建数据库并初始化表结构
- 插入示例数据
- 执行超时任务检测和取消
- 显示各种查询结果

### 2. 手动操作数据库

```bash
# 初始化数据库
sqlite3 task_scheduler.db < task_scheduler.sql

# 查看所有任务
sqlite3 task_scheduler.db "SELECT * FROM task_scheduler;"

# 查看运行中的任务
sqlite3 task_scheduler.db "SELECT * FROM v_task_overview WHERE status = 'running';"

# 查看任务日志
sqlite3 task_scheduler.db "SELECT * FROM v_recent_logs LIMIT 20;"
```

## 表结构

### task_scheduler - 任务主表

| 字段 | 类型 | 说明 |
|------|------|------|
| task_id | INTEGER | 主键，自增 |
| task_name | TEXT | 任务名称 |
| task_type | TEXT | 任务类型 |
| status | TEXT | 状态：pending/running/completed/cancelled/failed |
| priority | INTEGER | 优先级（数字越大优先级越高） |
| scheduled_at | TEXT | 计划执行时间 (ISO8601) |
| started_at | TEXT | 实际开始执行时间 |
| completed_at | TEXT | 完成时间 |
| timeout_seconds | INTEGER | 超时时间（秒） |
| retry_count | INTEGER | 已重试次数 |
| max_retries | INTEGER | 最大重试次数 |
| payload | TEXT | 任务参数 (JSON) |
| error_message | TEXT | 错误信息 |
| created_at | TEXT | 创建时间 |
| updated_at | TEXT | 更新时间 |

### task_logs - 任务日志表

| 字段 | 类型 | 说明 |
|------|------|------|
| log_id | INTEGER | 主键，自增 |
| task_id | INTEGER | 关联任务 ID |
| log_level | TEXT | 日志级别：debug/info/warn/error |
| message | TEXT | 日志内容 |
| metadata | TEXT | 额外元数据 (JSON) |
| created_at | TEXT | 创建时间 |

## 常用操作

### 注册新任务

```sql
INSERT INTO task_scheduler (task_name, task_type, status, priority, scheduled_at, timeout_seconds, payload)
VALUES (
    '数据备份',
    'backup',
    'pending',
    10,
    datetime('now', '+1 hour'),
    1800,
    '{"target": "/data/backup", "compress": true}'
);
```

### 开始执行任务

```sql
UPDATE task_scheduler
SET
    status = 'running',
    started_at = datetime('now'),
    updated_at = datetime('now')
WHERE task_id = 1;
```

### 完成任务

```sql
UPDATE task_scheduler
SET
    status = 'completed',
    completed_at = datetime('now'),
    updated_at = datetime('now')
WHERE task_id = 1;
```

### 查询超时任务并取消

```sql
-- 查询超时任务
SELECT
    task_id,
    task_name,
    started_at,
    timeout_seconds,
    CAST((julianday('now') - julianday(started_at)) * 86400 AS INTEGER) as elapsed_seconds
FROM task_scheduler
WHERE status = 'running'
  AND started_at IS NOT NULL
  AND (julianday('now') - julianday(started_at)) * 86400 > timeout_seconds;

-- 取消超时任务
UPDATE task_scheduler
SET
    status = 'cancelled',
    completed_at = datetime('now'),
    error_message = '任务执行超时，已被系统自动取消',
    updated_at = datetime('now')
WHERE status = 'running'
  AND started_at IS NOT NULL
  AND (julianday('now') - julianday(started_at)) * 86400 > timeout_seconds;
```

### 添加任务日志

```sql
INSERT INTO task_logs (task_id, log_level, message, metadata)
VALUES (
    1,
    'info',
    '任务开始执行',
    '{"worker_count": 4}'
);
```

## 实用视图

### v_task_overview - 任务概览

显示所有任务及其当前运行状态（包括已运行时长和剩余时间）：

```sql
SELECT * FROM v_task_overview;
```

### v_task_stats - 任务统计

按任务类型和状态统计任务数量：

```sql
SELECT * FROM v_task_stats;
```

### v_recent_logs - 最近日志

显示最近 100 条任务日志：

```sql
SELECT * FROM v_recent_logs LIMIT 20;
```

## 边界情况处理

### 1. 防止重复插入

```sql
INSERT INTO task_scheduler (task_name, task_type, status, priority, scheduled_at, timeout_seconds)
SELECT '数据备份', 'backup', 'pending', 10, datetime('now', '+1 hour'), 1800
WHERE NOT EXISTS (
    SELECT 1 FROM task_scheduler
    WHERE task_name = '数据备份' AND status = 'pending'
);
```

### 2. 失败任务重试

```sql
UPDATE task_scheduler
SET
    status = 'pending',
    retry_count = retry_count + 1,
    started_at = NULL,
    scheduled_at = datetime('now', '+5 minutes'),
    updated_at = datetime('now')
WHERE status = 'failed'
  AND retry_count < max_retries;
```

### 3. 清理历史数据

```sql
-- 清理 30 天前的日志
DELETE FROM task_logs WHERE created_at < datetime('now', '-30 days');

-- 清理 90 天前完成的任务
DELETE FROM task_scheduler
WHERE status IN ('completed', 'cancelled')
  AND completed_at < datetime('now', '-90 days');
```

### 4. 重置卡住的任务

```sql
UPDATE task_scheduler
SET
    status = 'cancelled',
    error_message = '任务长时间未执行，已被系统取消',
    completed_at = datetime('now'),
    updated_at = datetime('now')
WHERE status = 'pending'
  AND scheduled_at < datetime('now', '-7 days');
```

## 索引优化

已为常用查询创建以下索引：

- `idx_task_status` - 按状态查询
- `idx_task_scheduled_at` - 按计划时间查询
- `idx_task_status_scheduled` - 复合索引（状态+计划时间）
- `idx_task_logs_task_id` - 按任务 ID 查询日志
- `idx_task_logs_created_at` - 按时间查询日志

## 使用场景

1. **定时任务调度器**：配合 cron 或定时脚本执行任务
2. **后台任务队列**：管理异步任务和批处理作业
3. **任务监控系统**：跟踪任务执行状态和性能指标
4. **轻量级工作流引擎**：编排多个依赖任务

## 注意事项

- 时间字段统一使用 ISO8601 格式（`datetime('now')`）
- 超时检测基于 `julianday()` 函数计算时间差
- JSON 字段（payload/metadata）使用 SQLite 的 JSON 函数操作
- 外键约束需要启用：`PRAGMA foreign_keys = ON;`

## 许可证

MIT License
