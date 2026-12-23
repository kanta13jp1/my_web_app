/* muse-games-score.js — まいにち1本ゲーム共通スコア基盤 (フェーズ1)
 *
 * 設計: ~/workspace/daily-games/RANKING_DESIGN.md
 * - スコアの永続化先は Supabase の public.game_scores (全ゲーム共通)。
 *   静的ページから生 fetch で PostgREST を直接呼ぶ (Day 1 の実績方式)。
 *   anon key は公開前提で、保護は RLS 側 (anon は SELECT と INSERT のみ)。
 * - プレイヤー識別は (B) ニックネーム + 端末ローカルID:
 *   localStorage の museGamesPlayerId (UUID) と museGamesPlayerName。
 *   Day 1 の旧キー hoshiPlayerName からは自動で読み替える。
 * - ランキング集計はサーバー側ビュー (game_rankings_* / game_overall_rankings
 *   / game_streaks) で行い、クライアントは取得と表示だけを行う。
 *
 * 使い方 (ゲーム側):
 *   <script src="/games/common/muse-games-score.js"></script>
 *   var mgUI = MuseGames.mountGameUI({
 *     canvas: canvas, slug: "manekko-light",
 *     theme: { accent: "#ffd94d", panel: "rgba(29,20,51,.97)", ... },
 *     getResult: function () { return { score: score, level: level, playSeconds: sec }; }
 *   });
 *   startGame() で mgUI.hideAll()、gameOver() で mgUI.showOver() を呼ぶ。
 *   入力ハンドラでは mgUI.isPanelOpen() の間はゲーム操作を受け付けない。
 */
(function (global) {
  "use strict";

  var SB_URL = "https://smmkxxavexumewbfaqpy.supabase.co";
  var SB_ANON = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InNtbWt4eGF2ZXh1bWV3YmZhcXB5Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3NjA2OTExNzYsImV4cCI6MjA3NjI2NzE3Nn0.U2OsYRYFvbpu2QjTwXulJ67v9wouMMpn0y9B9K5-WHw";
  var CLIENT_VERSION = "ranking-phase1";
  var ID_KEY = "museGamesPlayerId";
  var NAME_KEY = "museGamesPlayerName";
  var LEGACY_NAME_KEY = "hoshiPlayerName";

  // ---- プレイヤー識別 ----
  function uuidv4() {
    var b = new Uint8Array(16);
    if (global.crypto && global.crypto.getRandomValues) {
      global.crypto.getRandomValues(b);
    } else {
      for (var i = 0; i < 16; i++) b[i] = Math.floor(Math.random() * 256);
    }
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    function h(n) { return ("0" + n.toString(16)).slice(-2); }
    return h(b[0]) + h(b[1]) + h(b[2]) + h(b[3]) + "-" +
      h(b[4]) + h(b[5]) + "-" + h(b[6]) + h(b[7]) + "-" +
      h(b[8]) + h(b[9]) + "-" +
      h(b[10]) + h(b[11]) + h(b[12]) + h(b[13]) + h(b[14]) + h(b[15]);
  }

  function lsGet(key) {
    try { return global.localStorage.getItem(key); } catch (e) { return null; }
  }
  function lsSet(key, val) {
    try { global.localStorage.setItem(key, val); } catch (e) {}
  }

  function getPlayerId() {
    var id = lsGet(ID_KEY);
    if (!id) {
      id = uuidv4();
      lsSet(ID_KEY, id);
    }
    return id;
  }

  function getPlayerName() {
    var name = lsGet(NAME_KEY);
    if (!name) {
      name = lsGet(LEGACY_NAME_KEY) || "";
      if (name) lsSet(NAME_KEY, name);
    }
    return name;
  }

  function setPlayerName(name) {
    lsSet(NAME_KEY, name);
    lsSet(LEGACY_NAME_KEY, name);
  }

  function cleanName(raw) {
    var n = (raw || "").replace(/^\s+|\s+$/g, "").slice(0, 12);
    return n || "ゲスト";
  }

  // ---- 日付 (Asia/Tokyo 基準) ----
  function pad2(n) { return ("0" + n).slice(-2); }
  function jstDate(offsetDays) {
    var d = new Date(Date.now() + 9 * 60 * 60 * 1000 + (offsetDays || 0) * 86400000);
    return d.getUTCFullYear() + "-" + pad2(d.getUTCMonth() + 1) + "-" + pad2(d.getUTCDate());
  }
  function jstToday() { return jstDate(0); }
  function jstWeekStart() {
    var d = new Date(Date.now() + 9 * 60 * 60 * 1000);
    var diff = (d.getUTCDay() + 6) % 7; // 月曜日始まり
    d.setUTCDate(d.getUTCDate() - diff);
    return d.getUTCFullYear() + "-" + pad2(d.getUTCMonth() + 1) + "-" + pad2(d.getUTCDate());
  }

  // ---- PostgREST 通信 ----
  function sbHeaders() {
    return {
      "apikey": SB_ANON,
      "Authorization": "Bearer " + SB_ANON,
      "Content-Type": "application/json"
    };
  }

  function restGet(path) {
    return fetch(SB_URL + "/rest/v1/" + path, {
      method: "GET",
      headers: sbHeaders()
    }).then(function (res) {
      if (!res.ok) throw new Error("status " + res.status);
      return res.json();
    });
  }

  function submitScore(result) {
    var headers = sbHeaders();
    headers["Prefer"] = "return=minimal";
    var body = {
      game_slug: result.slug,
      player_id: getPlayerId(),
      player_name: cleanName(result.playerName != null ? result.playerName : getPlayerName()),
      score: Math.floor(result.score) || 0,
      level: result.level != null ? result.level : null,
      play_seconds: result.playSeconds != null ? Math.max(0, Math.floor(result.playSeconds)) : null,
      client_version: CLIENT_VERSION
    };
    return fetch(SB_URL + "/rest/v1/game_scores", {
      method: "POST",
      headers: headers,
      body: JSON.stringify(body)
    }).then(function (res) {
      if (!res.ok) throw new Error("status " + res.status);
      return body;
    });
  }

  var PERIOD_VIEWS = {
    all: { view: "game_rankings_alltime", filter: null },
    daily: { view: "game_rankings_daily", filter: function () { return "play_date=eq." + jstToday(); } },
    weekly: { view: "game_rankings_weekly", filter: function () { return "week_start=eq." + jstWeekStart(); } }
  };

  function rankingPath(slug, period, limit, extra) {
    var conf = PERIOD_VIEWS[period] || PERIOD_VIEWS.all;
    var q = conf.view +
      "?select=player_id,player_name,score,rank_no,created_at" +
      "&game_slug=eq." + encodeURIComponent(slug) +
      "&order=rank_no.asc&limit=" + (limit || 10);
    var f = conf.filter ? conf.filter() : null;
    if (f) q += "&" + f;
    if (extra) q += "&" + extra;
    return q;
  }

  function fetchRanking(opts) {
    return restGet(rankingPath(opts.slug, opts.period || "all", opts.limit || 10, null));
  }

  // 自分のベスト行 (順位つき)。期間内に自分の登録がなければ null。
  function fetchMyRank(slug, period) {
    return restGet(rankingPath(slug, period, 1,
      "player_id=eq." + getPlayerId() + "&order=score.desc,created_at.asc"))
      .then(function (rows) { return rows && rows.length ? rows[0] : null; });
  }

  function fetchMyBest(slug) {
    return restGet("game_scores?select=score,created_at" +
      "&game_slug=eq." + encodeURIComponent(slug) +
      "&player_id=eq." + getPlayerId() +
      "&order=score.desc,created_at.asc&limit=1")
      .then(function (rows) { return rows && rows.length ? rows[0] : null; });
  }

  function fetchOverall(limit) {
    return restGet("game_overall_rankings?select=player_id,player_name,total_points,games_played,rank_no" +
      "&order=rank_no.asc&limit=" + (limit || 10));
  }

  function fetchMyOverall() {
    return restGet("game_overall_rankings?select=player_id,player_name,total_points,games_played,rank_no" +
      "&player_id=eq." + getPlayerId())
      .then(function (rows) { return rows && rows.length ? rows[0] : null; });
  }

  function fetchStreak() {
    return restGet("game_streaks?select=current_streak,longest_streak,total_days,last_play_date" +
      "&player_id=eq." + getPlayerId())
      .then(function (rows) { return rows && rows.length ? rows[0] : null; });
  }

  // ---- ゲーム用 UI (登録フォーム + ランキングパネル) ----
  var styleInjected = false;
  function injectStyle() {
    if (styleInjected) return;
    styleInjected = true;
    var css = [
      ".mgOverlay{position:fixed;z-index:5;pointer-events:none;font-family:inherit;}",
      ".mgBtn{pointer-events:auto;background:var(--mg-panel);color:var(--mg-text);border:1px solid var(--mg-border);border-radius:999px;padding:8px 16px;font-size:14px;font-family:inherit;cursor:pointer;}",
      ".mgBtn.accent{background:var(--mg-accent);color:var(--mg-accent-text);border-color:var(--mg-accent);font-weight:bold;}",
      ".mgBtn:disabled{opacity:.55;cursor:default;}",
      ".mgBtn.on{background:var(--mg-accent);color:var(--mg-accent-text);border-color:var(--mg-accent);font-weight:bold;}",
      ".mgRankBtnTitle{position:absolute;left:10px;top:10px;display:none;white-space:nowrap;}",
      ".mgOverUI{position:absolute;left:50%;top:70%;transform:translateX(-50%);width:88%;display:none;text-align:center;pointer-events:none;}",
      ".mgRegRow{display:flex;gap:8px;justify-content:center;align-items:center;}",
      ".mgNameInput{pointer-events:auto;width:48%;background:var(--mg-input);color:#fff;border:1px solid var(--mg-border);border-radius:999px;padding:8px 14px;font-size:14px;font-family:inherit;outline:none;}",
      ".mgRegStatus{margin-top:8px;font-size:13px;color:var(--mg-sub);min-height:18px;text-shadow:0 1px 3px rgba(0,0,0,.7);}",
      ".mgRankBtnOver{margin-top:10px;}",
      ".mgPanel{position:absolute;left:50%;top:50%;transform:translate(-50%,-50%);width:88%;max-height:88%;overflow-y:auto;display:none;pointer-events:auto;background:var(--mg-panel);border:1px solid var(--mg-border);border-radius:14px;padding:14px 16px;color:var(--mg-text);box-shadow:0 8px 40px rgba(0,0,0,.55);}",
      ".mgRankHead{display:flex;justify-content:space-between;align-items:center;font-size:17px;font-weight:bold;margin-bottom:8px;}",
      ".mgRankClose{background:none;border:none;color:var(--mg-sub);font-size:18px;font-family:inherit;cursor:pointer;padding:2px 6px;}",
      ".mgTabs{display:flex;gap:6px;margin-bottom:8px;}",
      ".mgTabs .mgBtn{padding:5px 12px;font-size:13px;}",
      ".mgRankRow{display:flex;align-items:center;gap:10px;padding:6px 8px;border-radius:8px;font-size:15px;}",
      ".mgRankRow.me{background:rgba(255,217,77,.18);color:var(--mg-accent);font-weight:bold;}",
      ".mgRankNo{width:3em;color:var(--mg-sub);flex-shrink:0;}",
      ".mgRankRow.me .mgRankNo{color:var(--mg-accent);}",
      ".mgRankName{flex:1;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;text-align:left;}",
      ".mgRankScore{flex-shrink:0;}",
      ".mgRankMsg{padding:14px 4px;font-size:14px;color:var(--mg-sub);text-align:center;}",
      ".mgRankFoot{margin-top:8px;font-size:13px;color:var(--mg-sub);text-align:center;}",
      ".mgHubLink{display:inline-block;margin-top:10px;pointer-events:auto;color:var(--mg-sub);font-size:13px;text-decoration:underline;}"
    ].join("\n");
    var style = document.createElement("style");
    style.textContent = css;
    document.head.appendChild(style);
  }

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text != null) e.textContent = text;
    return e;
  }

  function mountGameUI(opts) {
    injectStyle();
    var canvas = opts.canvas;
    var slug = opts.slug;
    var theme = opts.theme || {};
    var overlay = el("div", "mgOverlay");
    overlay.style.setProperty("--mg-accent", theme.accent || "#ffd94d");
    overlay.style.setProperty("--mg-accent-text", theme.accentText || "#4a3200");
    overlay.style.setProperty("--mg-panel", theme.panel || "rgba(13,18,45,.97)");
    overlay.style.setProperty("--mg-border", theme.border || "rgba(159,180,255,.55)");
    overlay.style.setProperty("--mg-text", theme.text || "#dfe8ff");
    overlay.style.setProperty("--mg-sub", theme.sub || "#9fb4ff");
    overlay.style.setProperty("--mg-input", theme.input || "rgba(11,16,38,.92)");

    var rankBtnTitle = el("button", "mgBtn mgRankBtnTitle", "🏆 ランキング");
    rankBtnTitle.type = "button";
    var overUI = el("div", "mgOverUI");
    var regRow = el("div", "mgRegRow");
    var nameInput = el("input", "mgNameInput");
    nameInput.type = "text";
    nameInput.maxLength = 12;
    nameInput.autocomplete = "off";
    nameInput.placeholder = "名前（12文字まで）";
    var submitBtn = el("button", "mgBtn accent", "ランキングに登録");
    submitBtn.type = "button";
    regRow.appendChild(nameInput);
    regRow.appendChild(submitBtn);
    var regStatus = el("div", "mgRegStatus");
    var rankBtnOver = el("button", "mgBtn mgRankBtnOver", "🏆 ランキング");
    rankBtnOver.type = "button";
    overUI.appendChild(regRow);
    overUI.appendChild(regStatus);
    overUI.appendChild(rankBtnOver);
    // ゲーム間連携: ハブ (全ゲーム一覧・総合ランキング・ストリーク) への導線。
    // 全ゲーム共通 UI に置くことで、新規ゲームも組み込むだけで相互導線が付く。
    var hubLinkOver = el("a", "mgHubLink", "🎮 ゲーム一覧・総合ランキング");
    hubLinkOver.href = "/games/index.html";
    overUI.appendChild(el("div")).appendChild(hubLinkOver);

    var panel = el("div", "mgPanel");
    var head = el("div", "mgRankHead");
    head.appendChild(el("span", null, "🏆 ランキング"));
    var closeBtn = el("button", "mgRankClose", "✕");
    closeBtn.type = "button";
    head.appendChild(closeBtn);
    panel.appendChild(head);
    var tabs = el("div", "mgTabs");
    var tabDefs = [["all", "全期間"], ["daily", "今日"], ["weekly", "今週"]];
    var tabBtns = {};
    tabDefs.forEach(function (td) {
      var b = el("button", "mgBtn", td[1]);
      b.type = "button";
      b.addEventListener("click", function (e) {
        e.preventDefault();
        openRanking(td[0], null);
      });
      tabBtns[td[0]] = b;
      tabs.appendChild(b);
    });
    panel.appendChild(tabs);
    var body = el("div");
    panel.appendChild(body);
    var foot = el("div", "mgRankFoot");
    panel.appendChild(foot);
    var hubRow = el("div", "mgRankFoot");
    var hubLinkPanel = el("a", "mgHubLink", "🎮 ゲーム一覧・総合ランキング");
    hubLinkPanel.href = "/games/index.html";
    hubRow.appendChild(hubLinkPanel);
    panel.appendChild(hubRow);

    overlay.appendChild(rankBtnTitle);
    overlay.appendChild(overUI);
    overlay.appendChild(panel);
    document.body.appendChild(overlay);

    function syncOverlay() {
      var r = canvas.getBoundingClientRect();
      overlay.style.left = r.left + "px";
      overlay.style.top = r.top + "px";
      overlay.style.width = r.width + "px";
      overlay.style.height = r.height + "px";
    }
    global.addEventListener("resize", syncOverlay);
    syncOverlay();

    var submitting = false;
    var submitted = false;
    var submittedScore = null;
    var currentPeriod = "all";
    var savedName = getPlayerName();
    if (savedName) nameInput.value = savedName;

    function renderRows(rows, hiScore) {
      body.textContent = "";
      if (!rows || rows.length === 0) {
        body.appendChild(el("div", "mgRankMsg", "まだ登録がありません。最初の登録を目指そう！"));
        return;
      }
      var myId = getPlayerId();
      var highlighted = false;
      rows.forEach(function (row) {
        var div = el("div", "mgRankRow");
        if (row.player_id === myId &&
            (!highlighted && (hiScore == null || row.score === hiScore))) {
          div.className += " me";
          highlighted = true;
        }
        div.appendChild(el("span", "mgRankNo", row.rank_no + "位"));
        div.appendChild(el("span", "mgRankName", row.player_name));
        div.appendChild(el("span", "mgRankScore", row.score + "点"));
        body.appendChild(div);
      });
    }

    function openRanking(period, hiScore) {
      currentPeriod = period || "all";
      Object.keys(tabBtns).forEach(function (k) {
        tabBtns[k].className = "mgBtn" + (k === currentPeriod ? " on" : "");
      });
      panel.style.display = "block";
      body.textContent = "";
      body.appendChild(el("div", "mgRankMsg", "読み込み中…"));
      foot.textContent = "";
      fetchRanking({ slug: slug, period: currentPeriod, limit: 10 })
        .then(function (rows) {
          renderRows(rows, hiScore);
          return fetchMyRank(slug, currentPeriod);
        })
        .then(function (mine) {
          if (mine) {
            foot.textContent = "あなたのベスト: " + mine.score + "点（" + mine.rank_no + "位）";
          }
        })
        .catch(function () {
          body.textContent = "";
          body.appendChild(el("div", "mgRankMsg", "ランキングを取得できませんでした。"));
          var retry = el("button", "mgBtn", "再読み込み");
          retry.type = "button";
          retry.addEventListener("click", function () { openRanking(currentPeriod, hiScore); });
          body.appendChild(retry);
        });
    }

    function doSubmit() {
      if (submitting || submitted) return;
      var result = opts.getResult();
      var name = cleanName(nameInput.value);
      savedName = name;
      setPlayerName(name);
      submitting = true;
      submitBtn.disabled = true;
      submitBtn.textContent = "送信中…";
      regStatus.textContent = "ランキングに登録しています…";
      result.slug = slug;
      result.playerName = name;
      submitScore(result).then(function (bodySent) {
        submitting = false;
        submitted = true;
        submittedScore = bodySent.score;
        submitBtn.textContent = "登録しました";
        regStatus.textContent = "登録しました！";
        openRanking("all", submittedScore);
      }).catch(function () {
        submitting = false;
        submitBtn.disabled = false;
        submitBtn.textContent = "ランキングに登録";
        regStatus.textContent = "登録に失敗しました。通信環境を確認してもう一度お試しください。";
      });
    }

    submitBtn.addEventListener("click", function (e) { e.preventDefault(); doSubmit(); });
    rankBtnTitle.addEventListener("click", function (e) { e.preventDefault(); openRanking("all", null); });
    rankBtnOver.addEventListener("click", function (e) {
      e.preventDefault();
      openRanking("all", submitted ? submittedScore : null);
    });
    closeBtn.addEventListener("click", function (e) {
      e.preventDefault();
      panel.style.display = "none";
    });

    var ctrl = {
      showTitle: function () {
        overUI.style.display = "none";
        panel.style.display = "none";
        rankBtnTitle.style.display = "block";
        syncOverlay();
      },
      showOver: function () {
        submitting = false;
        submitted = false;
        submittedScore = null;
        if (!nameInput.value && savedName) nameInput.value = savedName;
        submitBtn.disabled = false;
        submitBtn.textContent = "ランキングに登録";
        regStatus.textContent = "";
        rankBtnTitle.style.display = "none";
        overUI.style.display = "block";
        syncOverlay();
      },
      hideAll: function () {
        rankBtnTitle.style.display = "none";
        overUI.style.display = "none";
        panel.style.display = "none";
      },
      isPanelOpen: function () { return panel.style.display === "block"; },
      openRanking: openRanking,
      sync: syncOverlay
    };
    ctrl.showTitle();
    return ctrl;
  }

  global.MuseGames = {
    CLIENT_VERSION: CLIENT_VERSION,
    getPlayerId: getPlayerId,
    getPlayerName: getPlayerName,
    setPlayerName: setPlayerName,
    cleanName: cleanName,
    jstToday: jstToday,
    jstWeekStart: jstWeekStart,
    submitScore: submitScore,
    fetchRanking: fetchRanking,
    fetchMyRank: fetchMyRank,
    fetchMyBest: fetchMyBest,
    fetchOverall: fetchOverall,
    fetchMyOverall: fetchMyOverall,
    fetchStreak: fetchStreak,
    mountGameUI: mountGameUI
  };
})(window);
