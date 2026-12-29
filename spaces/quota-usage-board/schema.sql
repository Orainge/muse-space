-- 额度使用看板数据表（干净六表，无 legacy 按周三表）
-- 全部时间均为 Unix epoch 秒；用量按 UTC 小时桶存储，显示时按所选时区聚合日 / 周。

-- 每小时每分类的 token 总量（input + output）。cat2 为空字符串表示无二级（如「其他」）。
CREATE TABLE hour_cats (
  hour_ts INTEGER NOT NULL,          -- UTC 整点小时桶起始 epoch 秒
  cat1    TEXT    NOT NULL,          -- 一级：chat / exec / bg / other
  cat2    TEXT    NOT NULL DEFAULT '', -- 二级：main / side / mail / voice / subagent / browser / space / self_improve / feed / ''
  tokens  INTEGER NOT NULL,          -- 该小时该分类 input + output token 总量，非负
  PRIMARY KEY (hour_ts, cat1, cat2)
);

-- 每小时每个旁聊项目的 token 总量（同项目多旁聊已合并）。
CREATE TABLE hour_projects (
  hour_ts INTEGER NOT NULL,          -- UTC 整点小时桶起始 epoch 秒
  project TEXT    NOT NULL,          -- 旁聊项目名
  tokens  INTEGER NOT NULL,          -- 非负
  PRIMARY KEY (hour_ts, project)
);

-- 每次重新统计时记录的额度快照，用于算免费 / 额外额度的日、周增量。
CREATE TABLE quota_log (
  ts                    INTEGER NOT NULL PRIMARY KEY, -- 记录时刻 epoch 秒
  free_used_pct         REAL    NOT NULL,             -- 当时免费额度已用百分比，0-100
  extra_balance_tokens  INTEGER NOT NULL,             -- 当时额外额度余额（token），非负
  reset_at              INTEGER NOT NULL              -- 当时免费额度重置时刻 epoch 秒
);

-- 当前额度状态与覆盖范围（单行，id 恒为 1）。
CREATE TABLE quota_state (
  id                    INTEGER NOT NULL PRIMARY KEY CHECK (id = 1),
  free_used_pct         REAL,              -- 最新免费额度已用百分比，0-100；未统计过为 NULL
  extra_balance_tokens  INTEGER,           -- 最新额外额度余额（token）；未统计过为 NULL
  reset_at              INTEGER,           -- 最新重置时刻 epoch 秒；未统计过为 NULL
  stats_at              INTEGER,           -- 统计时间（数据截止时刻）epoch 秒；未统计过为 NULL
  coverage_start_hour   INTEGER,           -- 用量覆盖起始 UTC 小时桶；未统计过为 NULL
  coverage_end_hour     INTEGER            -- 用量覆盖结束 UTC 小时桶（不含）；未统计过为 NULL
);

-- 刷新任务状态与回调令牌（单行，id 恒为 1）。令牌只存 SHA-256 哈希，不存明文。
CREATE TABLE refresh_state (
  id           INTEGER NOT NULL PRIMARY KEY CHECK (id = 1),
  status       TEXT    NOT NULL DEFAULT 'idle', -- idle / pending / running / done / failed
  token_hash   TEXT,                            -- 回调令牌的 SHA-256 十六进制哈希
  requested_at INTEGER,                         -- 请求刷新时刻 epoch 秒
  started_at   INTEGER,                         -- 后台开始统计时刻 epoch 秒
  finished_at  INTEGER,                         -- 完成 / 失败时刻 epoch 秒
  error        TEXT                             -- 最近一次失败原因，成功时清空
);

-- 界面偏好（单行，id 恒为 1），服务端持久化，PC 与手机一致。
CREATE TABLE ui_prefs (
  id    INTEGER NOT NULL PRIMARY KEY CHECK (id = 1),
  unit  TEXT    NOT NULL DEFAULT 'b',      -- b（B(十亿)）/ yi（亿）/ ge（个）
  tz    TEXT    NOT NULL DEFAULT 'cst',    -- utc / cst（北京时间 UTC+8）/ pst（太平洋时间，固定 UTC-8）
  theme TEXT    NOT NULL DEFAULT 'system'  -- system / light / dark
);
