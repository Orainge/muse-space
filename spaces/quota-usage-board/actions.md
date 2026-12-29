# 额度使用看板 · 后端动作与刷新口径

版本：v1.0.0

共五个动作。没有 seedInitial 之类的预置动作：初始为空状态，首次刷新全量回填使用者自己的历史。

## 动作契约

### getData（只读，页面打开 / 切页签时调用）

返回页面渲染所需的全部快照：

- `quota`：最新免费额度已用百分比、额外额度余额、重置时刻、统计时间；从未统计过时为 null（页面显示空状态文案）。
- `coverage`：用量覆盖起止 UTC 小时桶；未统计过为 null。
- `hourCats`：`hour_cats` 全部行（hour_ts、cat1、cat2、tokens）。
- `hourProjects`：`hour_projects` 全部行（hour_ts、project、tokens）。
- `quotaLog`：`quota_log` 全部行（ts、free_used_pct、extra_balance_tokens、reset_at）。
- `prefs`：当前 ui_prefs。
- `refresh`：当前 refresh_state 的 status 与 error（不含令牌哈希）。

日 / 周聚合、分类百分比、免费 / 额外增量都在前端按所选时区计算，服务端只给原始小时桶与额度日志。

### savePrefs（写，单位 / 时区 / 配色切换时调用）

- 入参：`unit`（b / yi / ge）、`tz`（utc / cst / pst）、`theme`（system / light / dark），只更新传入的字段。
- 非法枚举值拒绝并报错，不落库。
- 写 ui_prefs 单行；返回最新 prefs。

### requestRefresh（写，点刷新并二次确认后调用）

- 前端先弹二次确认，文案要点：重新统计会消耗少量额度；确认后才调用本动作，取消不调用。
- 生成一次性回调令牌，只把其 SHA-256 哈希存入 refresh_state.token_hash，明文只交给后台统计任务。
- 置 status=pending、requested_at=当前时刻，清空 error；已有 pending / running 时不重复发起，返回当前状态。
- 触发后台统计任务（见「刷新统计口径」）；返回 status。

### saveStats（写，仅后台统计任务凭回调令牌调用）

- 校验令牌：入参令牌的 SHA-256 哈希须与 refresh_state.token_hash 一致，否则拒绝。
- 入参：覆盖范围（fromHour、toHour，UTC 整点 epoch 秒）、hourCats 行、hourProjects 行、额度快照（free_used_pct、extra_balance_tokens、reset_at、stats_at）。
- 校验（任一不合格整批拒绝、保留旧数据、置 status=failed 并记录 error）：
  - 所有 hour_ts 与 fromHour / toHour 均为 UTC 整点对齐（能被 3600 整除），且行 hour_ts 落在 [fromHour, toHour) 内。
  - tokens、extra_balance_tokens 非负整数；free_used_pct 在 0-100 之间。
  - 首次保存（库为空）：覆盖范围须包含使用者最早用量所在的完整额度周（fromHour 不晚于该周开始），以便最早周数据完整。
  - 后续保存：新覆盖与已有覆盖之间不得有缺口（fromHour 不晚于已有 coverage_end_hour），重叠部分以新数据覆盖旧数据（先删 [fromHour, toHour) 内旧行再写入）。
  - 旁聊项目 token 之和须等于旁聊（side）分类总量（按同一覆盖范围校验），不等则拒绝。
- 校验通过后在一个事务内：替换覆盖范围内 hour_cats / hour_projects、更新 quota_state（额度快照、stats_at、覆盖范围取并集）、向 quota_log 追加一条快照、置 status=done、finished_at=当前时刻、清空 token_hash 与 error。

### failRefresh（写，仅后台统计任务凭回调令牌调用）

- 校验令牌哈希同 saveStats。
- 入参：失败原因 error。
- 只置 status=failed、finished_at、error，清空 token_hash；已有数据原样保留，页面继续显示旧快照。

## 刷新统计口径（后台任务执行）

1. 查使用者本人当前的真实额度：免费额度已用百分比、额外额度余额、重置时刻 resetAt。
2. 确定回填范围：首次刷新全量回填，fromHour = 使用者最早用量记录所在的 UTC 小时桶；之后每次刷新只重刷最近 48 小时（fromHour = 当前 UTC 整点往前 48 小时），toHour = 当前 UTC 整点。
3. 汇总该范围内全部用量记录，按 UTC 小时桶聚合 input + output token 总量。
4. 二级分类映射：
   - 聊天：主聊天会话 → 主聊天；独立旁聊会话 → 旁聊；通过 Muse 邮箱收发 / 处理邮件 → 邮件；语音会话 → 语音。
   - 任务：子代理 → 子代理；浏览器任务 → 浏览器任务；创建 / 修改空间的构建任务 → 创建空间。
   - 后台任务：背景自我改进 → 背景自我改进；Feed 生成 → 动态。
   - 其他：未归入以上任何分类的用量。
   - 主聊天 session 在运行时确定为使用者本人的主聊天，绝不写死任何作者标识。
5. 旁聊按项目拆分：同项目的多个旁聊合并为一个项目行；不得把不相干的旁聊预先合并成「其他旁聊」之类的汇总行。项目行之和必须等于旁聊分类总量。
6. 周界由使用者本人的 resetAt 推导：本周 = [resetAt − 604800, resetAt)，往前每 604800 秒一周；绝不写死作者的重置星期 / 时刻锚点。日界为所选时区的午夜。
7. 时区聚合语义：存储恒为 UTC 小时桶；显示时把小时桶按所选时区（UTC / 北京时间 UTC+8 / 太平洋时间固定 UTC-8）归入日与周再求和。切换时区只改聚合与显示，不改存储。
8. 免费 / 额外额度增量：每次统计把当时的已用百分比与额外余额记入 quota_log。周免费额度使用量为该周已用百分比；日免费额度使用量由相邻记录百分比相减估算（跨重置拆分、整数百分点）；日 / 周额外额度使用量 = 开始时（或之前最近）余额 − 结束时（或之后最近，本周 / 今天用最新）余额。记录不足显示无数据；期间额外额度有新增时差值可能为负。过去周 / 日的额度增量不能回填编造。
9. 统计完成后凭回调令牌调 saveStats；失败调 failRefresh 并说明原因。

## 自动更新定时任务（复刻时按提示语另建）

空间本身不含定时任务。自动更新不要写死某个钟点，要根据使用者这个账户的额度重置时刻来定。复刻时把下面这段提示语交给使用者的 Muse 执行：

> 先查我这个账户的额度重置时间，然后建一个每天运行的自动更新定时任务：运行时刻为重置时刻的时分提前 30 分钟（例如重置时刻为 06:40，就每天 06:10 运行；重置时刻为 14:30，就每天 14:00 运行；时区用我所在的时区）。每次触发一次与手动刷新相同的重新统计（查真实额度、重刷最近 48 小时、saveStats 写回）。报告规则：平时静默，不向我报告；仅在每周重置日的那次运行报告本周最终已用百分比；刷新失败时仍报告失败。以后重置时刻变了，把任务的运行时刻同步改到新重置时刻提前 30 分钟。
