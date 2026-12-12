(() => {
  "use strict";

  const stageEl = document.getElementById("stage");
  const topStripEl = document.getElementById("top-strip");
  const matrixAreaEl = document.getElementById("matrix-area");

  const state = {
    snapshot: null,
    insets: { top: 28, bottom: 72, left: 0, right: 0, desktopRightReserve: 0 },
    settings: {
      textStyle: "light",
      showCanvasBackdrop: false,
      desktopIconSpace: "auto",
      userName: "",
      showRemindersOnCanvas: true,
      showCalendarOnCanvas: true
    },
    power: {
      paused: false,
      targetFps: 30,
      reduceMotion: false
    },
    pendingBurst: null,
    lastGreetingPhrase: "",
    layoutMetrics: {
      availableW: 1100,
      availableH: 700
    }
  };

  function escapeHtml(text) {
    return String(text)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  const VALID_TEXT_STYLES = new Set(["dark", "light"]);

  function applyInsetsAndTheme() {
    const mode = VALID_TEXT_STYLES.has(state.settings.textStyle)
      ? state.settings.textStyle
      : "light";
    document.body.setAttribute("data-theme", mode);
    document.body.classList.toggle("has-backdrop", Boolean(state.settings.showCanvasBackdrop));
    document.body.classList.toggle("reduce-motion", Boolean(state.power.reduceMotion));

    const w = window.innerWidth || 1440;
    const h = window.innerHeight || 900;
    const desktopReserve = Number(state.insets.desktopRightReserve) || 0;

    // Clear the menu bar & sakura branch top-left, keep horizon/lake/lantern bottom clear,
    // and reserve Desktop icon column space on the right while scaling smoothly across screen sizes.
    const top = Math.max(Math.min(84, Math.round(h * 0.062)), (Number(state.insets.top) || 0) + 28);
    const bottom = Math.max(Math.min(140, Math.round(h * 0.125)), (Number(state.insets.bottom) || 0) + 42);
    const leftBase = Math.max(56, Math.min(200, Math.round(w * 0.105)));
    const left = Math.max(leftBase, (Number(state.insets.left) || 0) + 28);
    const rightMin = state.settings.desktopIconSpace === "none"
      ? 36
      : Math.max(56, Math.min(170, Math.round(w * 0.088)));
    const right = Math.max(rightMin, (Number(state.insets.right) || 0) + 24 + desktopReserve);

    stageEl.style.padding = `${top}px ${right}px ${bottom}px ${left}px`;
    state.layoutMetrics = {
      availableW: Math.max(480, w - left - right),
      availableH: Math.max(320, h - top - bottom)
    };
  }

  function buildSparklineSVG(dailyPercentages, todayDay) {
    const W = 560;
    const H = 68;
    const padX = 6;
    const padY = 10;
    const usableW = W - padX * 2;
    const usableH = H - padY * 2;

    const totalDays = Math.max(1, dailyPercentages.length);
    const activeCount = Math.max(1, Math.min(todayDay, totalDays));

    const pts = [];
    for (let i = 0; i < activeCount; i++) {
      const x = padX + (totalDays > 1 ? (i / (totalDays - 1)) * usableW : usableW * 0.5);
      const y = padY + (1 - Math.max(0, Math.min(1, dailyPercentages[i]))) * usableH;
      pts.push({ x, y });
    }

    let linePath = "";
    if (pts.length === 1) {
      linePath = `M ${pts[0].x.toFixed(2)} ${pts[0].y.toFixed(2)}`;
    } else if (pts.length > 1) {
      linePath = `M ${pts[0].x.toFixed(2)} ${pts[0].y.toFixed(2)}`;
      for (let i = 0; i < pts.length - 1; i++) {
        const p0 = pts[i];
        const p1 = pts[i + 1];
        const cx = ((p0.x + p1.x) * 0.5).toFixed(2);
        linePath += ` C ${cx} ${p0.y.toFixed(2)}, ${cx} ${p1.y.toFixed(2)}, ${p1.x.toFixed(2)} ${p1.y.toFixed(2)}`;
      }
    }

    const lastPt = pts[pts.length - 1];
    const gridYs = [0.28, 0.58, 0.88].map(r => (padY + r * usableH).toFixed(1));

    return `
      <svg class="sparkline-svg" viewBox="0 0 ${W} ${H}" preserveAspectRatio="none">
        ${gridYs.map(y => `<line x1="${padX}" y1="${y}" x2="${W - padX}" y2="${y}" stroke="var(--grid-line)" stroke-dasharray="2 4" stroke-width="1" />`).join("")}
        ${linePath ? `
          <path d="${linePath}" fill="none" stroke="var(--accent-wash-soft)" stroke-width="6" stroke-linecap="round" />
          <path d="${linePath}" fill="none" stroke="var(--accent-ink)" stroke-width="2.6" stroke-linecap="round" />
        ` : ""}
        ${lastPt ? `
          <circle cx="${lastPt.x.toFixed(2)}" cy="${lastPt.y.toFixed(2)}" r="6" fill="var(--accent-wash-soft)" />
          <circle cx="${lastPt.x.toFixed(2)}" cy="${lastPt.y.toFixed(2)}" r="3.4" fill="var(--accent-ink)" />
        ` : ""}
      </svg>
    `;
  }

  function timeGreetingPhrase(now = new Date()) {
    const hour = now.getHours();
    if (hour >= 5 && hour < 12) return "Good morning";
    if (hour >= 12 && hour < 17) return "Good afternoon";
    if (hour >= 17 && hour < 22) return "Good evening";
    return "Good night";
  }

  function formatGreeting(userName) {
    const phrase = timeGreetingPhrase();
    state.lastGreetingPhrase = phrase;
    const cleaned = (userName || "").trim();
    return cleaned ? `${phrase}, ${cleaned}` : phrase;
  }

  function formatFullDate(todayDateStr, fallbackMonthName, fallbackYear) {
    if (typeof todayDateStr === "string") {
      const parts = todayDateStr.split("-");
      if (parts.length === 3) {
        const dt = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]), 12, 0, 0);
        if (!Number.isNaN(dt.getTime())) {
          return new Intl.DateTimeFormat(undefined, {
            weekday: "long",
            month: "short",
            day: "numeric",
            year: "numeric"
          }).format(dt);
        }
      }
    }
    return `${fallbackMonthName} ${fallbackYear}`;
  }

  function buildEnsoRingSVG(percent) {
    const r = 30;
    const circumference = 2 * Math.PI * r;
    const pct = Math.max(0, Math.min(100, percent));
    const dashOffset = circumference * (1 - pct / 100);

    return `
      <svg width="78" height="78" viewBox="0 0 78 78">
        <circle cx="39" cy="39" r="${r}" fill="none" stroke="var(--track-bg)" stroke-width="5.5" />
        <circle cx="39" cy="39" r="${r + 2.2}" fill="none" stroke="var(--track-bg)" stroke-width="1.4" stroke-dasharray="140 16" transform="rotate(24 39 39)" />
        <circle cx="39" cy="39" r="${r - 2}" fill="none" stroke="var(--track-bg)" stroke-width="1.2" stroke-dasharray="110 28" transform="rotate(-40 39 39)" />
        <circle cx="39" cy="39" r="${r}" fill="none" stroke="var(--accent-ink)" stroke-width="5.5"
          stroke-linecap="round"
          stroke-dasharray="${circumference.toFixed(2)}"
          stroke-dashoffset="${dashOffset.toFixed(2)}"
          transform="rotate(-90 39 39)" />
      </svg>
    `;
  }

  function renderTopStrip(month) {
    const pct = Math.max(0, Math.min(100, month.overallPercent));
    const todayPct = month.todayDay > 0 && month.dailyPercentages.length >= month.todayDay
      ? Math.round(month.dailyPercentages[month.todayDay - 1] * 100)
      : 0;
    const greeting = formatGreeting(state.settings.userName);
    const fullDate = formatFullDate(state.snapshot && state.snapshot.todayDate, month.monthName, month.year);

    topStripEl.innerHTML = `
      <div class="brand-block">
        <div class="greeting-line" id="greeting-title">${escapeHtml(greeting)}</div>
        <div class="month-title">${escapeHtml(month.monthName)}</div>
        <div class="date-line">${escapeHtml(fullDate)}</div>
      </div>

      <div class="chart-block">
        <div class="chart-header">
          <span class="section-label">Daily Progress</span>
          <span class="today-pct">Today ${todayPct}%</span>
        </div>
        <div class="sparkline-wrap">
          ${buildSparklineSVG(month.dailyPercentages, month.todayDay)}
        </div>
      </div>

      <div class="donut-block">
        <div class="enso-wrap">
          ${buildEnsoRingSVG(pct)}
          <div class="enso-center">${pct}%</div>
        </div>
        <div class="donut-stats">
          <span class="section-label">Monthly</span>
          <span class="stat-val">${month.overallCompletedCount} / ${month.overallGoalCount}</span>
          <span class="stat-key">Check-ins vs goal</span>
        </div>
      </div>
    `;
  }

  function computeResponsiveSizing(habitCount, reminderCount, eventCount, daysInMonth) {
    const { availableW, availableH } = state.layoutMetrics;

    // Horizontal grid columns matched to live display width
    const colGap = availableW < 880 ? 2 : (availableW < 1180 ? 3 : 4);
    const nameColW = Math.max(124, Math.min(230, Math.round(availableW * 0.19)));
    const goalColW = Math.max(36, Math.min(46, Math.round(availableW * 0.04)));
    const progColW = Math.max(96, Math.min(160, Math.round(availableW * 0.145)));
    const totalGaps = (daysInMonth + 2) * colGap;
    const dayCellW = Math.max(11, (availableW - nameColW - goalColW - progColW - totalGaps) / Math.max(1, daysInMonth));
    const dotSize = Math.max(8, Math.min(15, Math.floor(dayCellW - 2)));

    // Vertical budget measured below top-strip and matrix headers
    const topStripH = topStripEl.offsetHeight || 105;
    const headerRowsH = 54; // week-row + days-header-row + small gap
    const budgetH = Math.max(140, availableH - topStripH - 12 - headerRowsH);

    const hasReminders = state.settings.showRemindersOnCanvas && reminderCount > 0;
    const hasEvents = state.settings.showCalendarOnCanvas && eventCount > 0;
    const hasBottomSection = hasReminders || hasEvents;
    const isSplitBottom = hasReminders && hasEvents && availableW >= 780;

    const reminderCols = availableW < 760
      ? 1
      : (isSplitBottom ? (availableW >= 1220 ? 2 : 1) : (reminderCount > 6 && availableW >= 1140 ? 3 : 2));
    const reminderGap = Math.max(8, Math.min(16, Math.round(budgetH * 0.025)));

    let visibleReminders = 0;
    let visibleEvents = 0;
    let bottomSectionH = 0;
    if (hasBottomSection) {
      const minHabitRowH = 24;
      const minHabitsH = Math.min(habitCount, 14) * minHabitRowH;
      const spaceAfterMinHabits = Math.max(0, budgetH - minHabitsH - reminderGap);
      const maxRowsBySpace = Math.max(1, Math.floor((spaceAfterMinHabits - 36) / 26));
      const maxBottomRows = Math.min(3, maxRowsBySpace);

      const reminderRowsNeeded = hasReminders ? Math.ceil(reminderCount / reminderCols) : 0;
      const eventRowsNeeded = hasEvents ? eventCount : 0;
      const usedRows = Math.max(1, Math.min(Math.max(reminderRowsNeeded, eventRowsNeeded), maxBottomRows));

      if (hasReminders) {
        visibleReminders = Math.min(reminderCount, usedRows * reminderCols);
      }
      if (hasEvents) {
        visibleEvents = Math.min(eventCount, usedRows);
      }
      bottomSectionH = reminderGap + 34 + usedRows * 26;
    }

    const habitsBudgetH = Math.max(48, budgetH - bottomSectionH);
    let habitRowH = 38;
    let visibleHabits = habitCount;
    if (habitCount > 0) {
      const idealRowH = Math.floor(habitsBudgetH / habitCount);
      habitRowH = Math.max(22, Math.min(40, idealRowH));
      const maxFittingHabits = Math.max(1, Math.floor(habitsBudgetH / habitRowH));
      visibleHabits = Math.min(habitCount, maxFittingHabits);
    }

    document.documentElement.style.setProperty("--habit-row-h", `${habitRowH}px`);
    document.documentElement.style.setProperty("--dot-size", `${dotSize}px`);
    document.documentElement.style.setProperty("--reminders-gap", `${reminderGap}px`);
    document.documentElement.style.setProperty("--reminder-cols", `${reminderCols}`);

    return {
      colGap,
      gridTemplate: `${nameColW}px repeat(${daysInMonth}, minmax(${Math.floor(dayCellW)}px, 1fr)) ${goalColW}px ${progColW}px`,
      visibleHabits,
      visibleReminders,
      visibleEvents,
      isSplitBottom
    };
  }

  function renderMonthlyMatrix(month) {
    const allHabits = month.habits || [];
    const allReminders = (state.snapshot && Array.isArray(state.snapshot.reminders)) ? state.snapshot.reminders : [];
    const allEvents = (state.snapshot && Array.isArray(state.snapshot.calendarEvents)) ? state.snapshot.calendarEvents : [];

    const showingReminders = state.settings.showRemindersOnCanvas && allReminders.length > 0;
    const showingEvents = state.settings.showCalendarOnCanvas && allEvents.length > 0;

    if (!allHabits.length && !showingReminders && !showingEvents) {
      matrixAreaEl.innerHTML = `<div class="empty-state">Add your first habit from the Daymark menu bar popover or Settings.</div>`;
      return;
    }

    const daysInMonth = month.daysInMonth;
    const layout = computeResponsiveSizing(allHabits.length, allReminders.length, allEvents.length, daysInMonth);
    const habits = allHabits.slice(0, layout.visibleHabits);

    let matrixBodyHtml = "";
    if (habits.length > 0) {
      const weekSpans = [];
      for (let start = 0; start < daysInMonth; start += 7) {
        const len = Math.min(7, daysInMonth - start);
        const wi = Math.min(4, Math.floor(start / 7));
        const baseTitle = len >= 4 ? `WEEK ${wi + 1}` : (len >= 2 ? `W${wi + 1}` : "");
        const activeEnd = Math.min(start + len, month.todayDay);
        const isCurrentWeek = month.todayDay > start && month.todayDay <= start + len;

        let scoreHtml = "";
        if (activeEnd > start && Array.isArray(month.dailyPercentages) && baseTitle) {
          let sum = 0;
          for (let d = start; d < activeEnd; d++) {
            sum += Number(month.dailyPercentages[d]) || 0;
          }
          const avgPct = Math.round((sum / (activeEnd - start)) * 100);
          scoreHtml = `<span class="week-score">· ${avgPct}%</span>`;
        }

        weekSpans.push({ baseTitle, scoreHtml, isCurrentWeek, len });
      }

      const rowStyle = `grid-template-columns: ${layout.gridTemplate}; column-gap: ${layout.colGap}px;`;
      const weekRowHtml = `
        <div class="week-row" style="${rowStyle}">
          <div class="habit-col-title">DAILY HABITS</div>
          ${weekSpans.map(w => `
            <div class="week-pill ${w.isCurrentWeek ? "is-current-week" : ""}" style="grid-column: span ${w.len};">
              <span>${w.baseTitle}</span>${w.scoreHtml}
            </div>
          `).join("")}
          <div class="goal-head">GOAL</div>
          <div class="progress-head">PROGRESS</div>
        </div>
      `;

      const dayHeadersHtml = `
        <div class="days-header-row" style="${rowStyle}">
          <div></div>
          ${month.weekdayLetters.map((letter, idx) => {
            const dayNum = idx + 1;
            const isToday = dayNum === month.todayDay;
            return `
              <div class="day-head ${isToday ? "is-today" : ""}">
                <span class="day-letter">${letter}</span>
                <span class="day-num-badge">${dayNum}</span>
              </div>
            `;
          }).join("")}
          <div></div>
          <div></div>
        </div>
      `;

      const flameSvg = `<svg width="9" height="11" viewBox="0 0 12 15" fill="none" aria-hidden="true"><path d="M6.4 1.2C6.4 1.2 9.4 4.1 9.4 7.4C9.4 8.2 9.1 8.9 8.7 9.4C9.1 9.0 9.6 8.3 9.7 7.3C10.5 8.3 11.0 9.6 10.8 11.0C10.5 13.1 8.6 14.3 6.2 14.3C3.5 14.3 1.4 12.4 1.4 9.6C1.4 6.7 3.7 4.4 5.0 3.0C5.6 2.3 6.4 1.2 6.4 1.2Z" fill="currentColor"/><path d="M6.2 7.5C6.2 7.5 7.8 8.9 7.8 10.6C7.8 11.7 7.0 12.6 5.9 12.6C4.8 12.6 4.0 11.7 4.0 10.5C4.0 9.2 5.2 8.2 6.2 7.5Z" fill="#FFF8EE" fill-opacity="0.55"/></svg>`;

      const rowsHtml = habits.map(habit => {
        const ratio = habit.monthGoal > 0 ? Math.min(1, habit.completedCount / habit.monthGoal) : 0;
        const pctWidth = Math.round(ratio * 100);
        const streakBadge = habit.currentStreak > 0
          ? `<span class="streak-tag">${flameSvg}<span>${habit.currentStreak}d</span></span>`
          : "";

        const cellsHtml = habit.days.map((done, idx) => {
          const dayNum = idx + 1;
          const dateStr = month.dateStrings[idx];
          const isToday = dayNum === month.todayDay;
          const isFuture = dayNum > month.todayDay;
          const burst = state.pendingBurst && state.pendingBurst.habitId === habit.id && state.pendingBurst.dateString === dateStr;

          const classes = [
            "check-dot",
            done ? "is-done" : "",
            isFuture && !done ? "is-future" : "",
            isToday && !done ? "is-today-pending" : "",
            burst ? "burst" : ""
          ].filter(Boolean).join(" ");

          return `
            <div class="check-cell">
              <div class="${classes}" data-habit-id="${escapeHtml(habit.id)}" data-date="${dateStr}"></div>
            </div>
          `;
        }).join("");

        return `
          <div class="habit-row" style="${rowStyle}">
            <div class="habit-name-cell">
              <span class="habit-dot-badge"></span>
              <span class="habit-name">${escapeHtml(habit.name)}</span>
              ${streakBadge}
            </div>
            ${cellsHtml}
            <div class="goal-cell">${habit.monthGoal}</div>
            <div class="progress-cell">
              <div class="bar-track">
                <div class="bar-fill" style="width: ${pctWidth}%;"></div>
              </div>
              <span class="progress-fraction">${habit.completedCount}/${habit.monthGoal}</span>
            </div>
          </div>
        `;
      }).join("");

      matrixBodyHtml = `
        ${weekRowHtml}
        ${dayHeadersHtml}
        <div class="habit-rows">
          ${rowsHtml}
        </div>
      `;
    }

    const calendarHtml = buildCalendarSection(layout.visibleEvents);
    const remindersHtml = buildRemindersSection(layout.visibleReminders);
    const bottomPanels = [calendarHtml, remindersHtml].filter(Boolean);
    const bottomSectionHtml = bottomPanels.length
      ? `<div class="bottom-panels ${bottomPanels.length > 1 && layout.isSplitBottom ? "has-both" : ""}">${bottomPanels.join("")}</div>`
      : "";

    matrixAreaEl.innerHTML = `
      <div class="month-grid">
        ${matrixBodyHtml}
        ${bottomSectionHtml}
      </div>
    `;
  }

  function buildCalendarSection(maxVisible) {
    if (!state.settings.showCalendarOnCanvas || maxVisible <= 0) return "";
    const allEvents = (state.snapshot && Array.isArray(state.snapshot.calendarEvents)) ? state.snapshot.calendarEvents : [];
    const events = allEvents.slice(0, maxVisible);
    if (!events.length) return "";

    const total = Math.max(events.length, Number(state.snapshot.totalUpcomingEventCount) || events.length);
    const extraCount = Math.max(0, total - events.length);
    const countLabel = extraCount > 0 ? `${total} upcoming (+${extraCount} more)` : `${total} upcoming`;

    const itemsHtml = events.map(ev => `
      <div class="reminder-item">
        <span class="calendar-dot ${ev.isHappeningNow ? "is-now" : ""}"></span>
        <span class="reminder-text">${escapeHtml(ev.title)}</span>
        <span class="reminder-due calendar-rel ${ev.isHappeningNow ? "is-now" : ""}">${escapeHtml(ev.isHappeningNow ? ev.relativeLabel : `${ev.timeLabel}`)}</span>
      </div>
    `).join("");

    return `
      <div class="reminders-section">
        <div class="reminders-header">
          <span class="reminders-title">Up Next</span>
          <span class="reminders-count">${escapeHtml(countLabel)}</span>
        </div>
        <div class="calendar-list">
          ${itemsHtml}
        </div>
      </div>
    `;
  }

  function buildRemindersSection(maxVisible) {
    if (!state.settings.showRemindersOnCanvas || maxVisible <= 0) return "";
    const allReminders = (state.snapshot && Array.isArray(state.snapshot.reminders)) ? state.snapshot.reminders : [];
    const reminders = allReminders.slice(0, maxVisible);
    if (!reminders.length) return "";

    const total = Math.max(reminders.length, Number(state.snapshot.totalReminderCount) || reminders.length);
    const extraCount = Math.max(0, total - reminders.length);
    const countLabel = extraCount > 0 ? `${total} open (+${extraCount} more)` : `${total} open`;

    const itemsHtml = reminders.map(item => `
      <div class="reminder-item">
        <span class="reminder-circle ${item.isOverdue ? "is-overdue" : ""}"></span>
        <span class="reminder-text">${escapeHtml(item.title)}</span>
        ${item.dueLabel ? `<span class="reminder-due ${item.isOverdue ? "is-overdue" : ""}">${escapeHtml(item.dueLabel)}</span>` : ""}
      </div>
    `).join("");

    return `
      <div class="reminders-section">
        <div class="reminders-header">
          <span class="reminders-title">Reminders</span>
          <span class="reminders-count">${escapeHtml(countLabel)}</span>
        </div>
        <div class="reminders-grid">
          ${itemsHtml}
        </div>
      </div>
    `;
  }

  function renderAll() {
    applyInsetsAndTheme();
    if (!state.snapshot || !state.snapshot.monthDashboard) return;

    renderTopStrip(state.snapshot.monthDashboard);
    renderMonthlyMatrix(state.snapshot.monthDashboard);
    state.pendingBurst = null;
  }

  window.addEventListener("resize", renderAll);

  // Swift -> JS bridge API (`window.dm*`)
  window.dmSetSnapshot = function (payload) {
    if (!payload || !payload.snapshot) return;
    state.snapshot = payload.snapshot;
    if (payload.insets) {
      state.insets = payload.insets;
    }
    renderAll();
  };

  window.dmTriggerCompletionBurst = function (habitId, dateString) {
    if (state.power.reduceMotion || state.power.paused) return;
    state.pendingBurst = { habitId, dateString };
    const selector = `.check-dot[data-habit-id="${habitId}"][data-date="${dateString}"]`;
    const el = matrixAreaEl.querySelector(selector);
    if (el) {
      el.classList.remove("burst");
      void el.offsetWidth;
      el.classList.add("burst");
      state.pendingBurst = null;
      return;
    }
    renderAll();
  };

  window.dmUpdateSettings = function (payload) {
    if (!payload) return;
    if (typeof payload.textStyle === "string") {
      state.settings.textStyle = payload.textStyle;
    }
    if (typeof payload.showCanvasBackdrop === "boolean") {
      state.settings.showCanvasBackdrop = payload.showCanvasBackdrop;
    }
    if (typeof payload.desktopIconSpace === "string") {
      state.settings.desktopIconSpace = payload.desktopIconSpace;
    }
    if (typeof payload.userName === "string") {
      state.settings.userName = payload.userName;
    }
    if (typeof payload.showRemindersOnCanvas === "boolean") {
      state.settings.showRemindersOnCanvas = payload.showRemindersOnCanvas;
    }
    if (typeof payload.showCalendarOnCanvas === "boolean") {
      state.settings.showCalendarOnCanvas = payload.showCalendarOnCanvas;
    }
    renderAll();
  };

  setInterval(() => {
    const phrase = timeGreetingPhrase();
    if (phrase !== state.lastGreetingPhrase) {
      const el = document.getElementById("greeting-title");
      if (el) {
        el.textContent = formatGreeting(state.settings.userName);
      }
    }
  }, 60000);

  window.dmSetPowerState = function (paused, targetFps, reduceMotion) {
    state.power.paused = Boolean(paused);
    state.power.targetFps = Number(targetFps) || 30;
    state.power.reduceMotion = Boolean(reduceMotion);
    applyInsetsAndTheme();
  };

  if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.daymarkBridge) {
    window.webkit.messageHandlers.daymarkBridge.postMessage({ type: "ready" });
  }
})();
