const DAY = 86400000;
const SHANGHAI_OFFSET_MS = 8 * 3600000;

function dayNumber(value) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(String(value ?? ''))) throw new Error(`invalid calendar day: ${value}`);
  const stamp = Date.parse(`${value}T00:00:00Z`);
  if (!Number.isFinite(stamp)) throw new Error(`invalid calendar day: ${value}`);
  const number = stamp / DAY;
  // 日历上不存在的日期会被 Date.parse 静默滚动到下个月，必须回读校验。
  if (dayString(number) !== value) throw new Error(`invalid calendar day: ${value}`);
  return number;
}

function dayString(number) {
  return new Date(number * DAY).toISOString().slice(0, 10);
}

function instant(day, hour) {
  return new Date(Date.parse(`${day}T00:00:00+08:00`) + hour * 3600000).toISOString();
}

// 周期唯一权威是主产品 config/daily-consumer.v1.json 的 schedule：
// anchorDay 是首个被覆盖的自然日，首个运行日是 anchorDay + intervalDays，每轮覆盖其前 intervalDays 个完整上海自然日。
export function collectionWindow(nowValue, schedule, existingDays = [], maxDelayHours = 4) {
  const now = new Date(nowValue);
  if (!nowValue || !Number.isFinite(now.getTime())) throw new Error('invalid now');
  const { timezone = 'Asia/Shanghai', anchorDay, intervalDays, hour = 8 } = schedule ?? {};
  if (timezone !== 'Asia/Shanghai') throw new Error(`unsupported schedule timezone: ${timezone}`);
  if (!Number.isSafeInteger(intervalDays) || intervalDays <= 0) throw new Error('invalid intervalDays');
  const anchorNumber = dayNumber(anchorDay);
  const localDay = new Date(now.getTime() + SHANGHAI_OFFSET_MS).toISOString().slice(0, 10);
  const cycles = Math.max(1, Math.floor((dayNumber(localDay) - anchorNumber) / intervalDays));
  const runDayNumber = anchorNumber + cycles * intervalDays;
  const runDay = dayString(runDayNumber);
  const targetDays = Array.from({ length: intervalDays }, (_, index) => dayString(runDayNumber - intervalDays + index));
  const dueStamp = Date.parse(instant(runDay, hour));
  const isDue = now.getTime() >= dueStamp;
  const existing = new Set(existingDays);
  const existingTargetDays = targetDays.filter((day) => existing.has(day));
  const missingTargetDays = targetDays.filter((day) => !existing.has(day));
  const graceStamp = dueStamp + maxDelayHours * 3600000;
  const targetRunStatus = !isDue
    ? 'not-due'
    : missingTargetDays.length === 0
      ? 'present'
      : now.getTime() < graceStamp
        ? 'missing'
        : 'overdue';
  const beforeEndNumber = runDayNumber - intervalDays - 1;
  const beforeEnd = dayString(beforeEndNumber);
  const uncoveredDays = anchorNumber <= beforeEndNumber
    ? Array.from({ length: beforeEndNumber - anchorNumber + 1 }, (_, index) => dayString(anchorNumber + index))
        .filter((day) => !existing.has(day))
    : [];

  return {
    timezone,
    lockedAt: now.toISOString(),
    now: now.toISOString(),
    runDay,
    dueAt: instant(runDay, hour),
    nextRunAt: isDue ? instant(dayString(runDayNumber + intervalDays), hour) : instant(runDay, hour),
    targetDay: targetDays.at(-1),
    targetDays,
    windowStart: new Date(Date.parse(`${targetDays[0]}T00:00:00+08:00`)).toISOString(),
    windowEnd: new Date(Date.parse(`${runDay}T00:00:00+08:00`)).toISOString(),
    isDue,
    existingTargetDays,
    missingTargetDays,
    missingTargetRun: isDue && missingTargetDays.length > 0,
    targetRunStatus,
    delayHours: isDue && missingTargetDays.length ? Number(((now.getTime() - dueStamp) / 3600000).toFixed(2)) : 0,
    daysToProduce: isDue ? missingTargetDays : [],
    uncoveredBeforeWindow: {
      startDay: anchorDay,
      endDay: beforeEnd,
      missingDays: uncoveredDays.length,
      automaticBackfillAllowed: false,
    },
    olderHistoryAllowed: false,
    emptySelectionAllowed: true,
    incompleteTargetDays: [],
    existingArtifactPolicy: 'existing complete artifacts must pass validate:run before reuse; never overwrite consumed runs',
    schedule: { timezone, anchorDay, intervalDays, hour },
  };
}
