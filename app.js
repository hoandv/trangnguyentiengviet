(function () {
  'use strict';

  var EXAM_MINUTES = 30;
  var QUESTIONS_PER_PAGE = 5;
  var MAX_QUESTIONS = 30; // từ câu 31 trở đi là phần đáp án, không hiển thị
  var STORE_KEY = 'tntv_lop2_state_v1';
  var USER_NAME = 'Học sinh lớp 2';
  var USER_SUB = 'Trạng Nguyên Tiếng Việt';
  var IMG = 'assets/images/';

  var app = document.getElementById('app');
  // window.EXAM_GROUPS = [{ id, name, exams: [{ id, title, date, questions }] }]  (sinh bởi tools/build-data.ps1)
  var groups = (window.EXAM_GROUPS || []).map(function (g) {
    return {
      id: g.id, name: g.name,
      exams: (g.exams || []).map(function (ex) {
        return { id: ex.id, title: ex.title, date: ex.date || '', group: g.id, groupName: g.name,
                 questions: (ex.questions || []).slice(0, MAX_QUESTIONS) };
      })
    };
  });
  var exams = [];
  groups.forEach(function (g) { exams = exams.concat(g.exams); });
  function findGroup(id) { return groups.filter(function (g) { return g.id === id; })[0]; }
  function findExam(id) { return exams.filter(function (x) { return x.id === id; })[0]; }

  /* ---------- lưu trạng thái ---------- */
  function loadState() {
    try { return JSON.parse(localStorage.getItem(STORE_KEY)) || {}; } catch (e) { return {}; }
  }
  function saveState(s) {
    try { localStorage.setItem(STORE_KEY, JSON.stringify(s)); } catch (e) { /* bỏ qua */ }
  }
  var state = loadState();
  function examState(id) {
    if (!state[id]) state[id] = { done: false, answers: {}, endAt: null, doneAt: null };
    return state[id];
  }

  /* ---------- tiện ích ---------- */
  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined && text !== null) e.textContent = text;
    return e;
  }
  function img(src, cls) {
    var i = el('img', cls); i.src = src; i.alt = ''; return i;
  }
  function pad(n) { return (n < 10 ? '0' : '') + n; }
  function fmt(sec) {
    sec = Math.max(0, sec);
    return pad(Math.floor(sec / 3600)) + ' : ' + pad(Math.floor(sec / 60) % 60) + ' : ' + pad(sec % 60);
  }
  // số câu giống tài liệu gốc (vd. "Câu hỏi 4"); dữ liệu cũ không có n thì đánh số 1..n
  function qNum(q, idx) { return q && q.n ? q.n : idx + 1; }
  function isAnswered(v) { return v !== undefined && v !== null && String(v).trim() !== ''; }

  var cleanup = null; // dọn timer khi đổi màn hình

  /* ---------- router ---------- */
  // #/nhom/<groupId>  : danh sách đề của 1 nhóm
  // #/thi/<examId>    : làm bài
  function route() {
    if (cleanup) { cleanup(); cleanup = null; }
    app.innerHTML = '';
    var m;
    if ((m = location.hash.match(/^#\/thi\/([\w-]+)$/)) && findExam(m[1])) { showExam(findExam(m[1])); return; }
    if ((m = location.hash.match(/^#\/(de\d+)$/)) && findExam(m[1])) { location.replace('#/thi/' + m[1]); return; }
    var g = (m = location.hash.match(/^#\/nhom\/([\w-]+)$/)) ? findGroup(m[1]) : null;
    showList(g || groups[0]);
  }
  window.addEventListener('hashchange', route);

  /* ---------- header (giống trang gốc) ---------- */
  function header(backHash, sub, title) {
    var bar = el('div', 'hdr');
    if (backHash) {
      var b = el('button', 'btn-back');
      b.type = 'button';
      b.appendChild(el('span', 'ic'));
      b.appendChild(document.createTextNode('Quay lại'));
      b.addEventListener('click', function () { location.hash = backHash; });
      bar.appendChild(b);
    } else {
      bar.appendChild(el('div', 'btn-back-placeholder'));
    }
    var banner = el('div', 'banner');
    banner.appendChild(el('div', 'banner-sub', sub));
    var t = el('div', 'banner-title', title); t.title = title;
    banner.appendChild(t);
    bar.appendChild(banner);

    var user = el('div', 'user');
    var avaWrap = el('div', 'ava-wrap');
    var ava = el('div', 'ava');
    ava.appendChild(img(IMG + 'avatar.svg'));
    avaWrap.appendChild(ava);
    user.appendChild(avaWrap);
    var uText = el('div', 'u-text');
    uText.appendChild(el('div', 'u-name', USER_NAME));
    uText.appendChild(el('div', 'u-sub', USER_SUB));
    user.appendChild(uText);
    bar.appendChild(user);
    return bar;
  }

  /* ---------- header trang "Ôn luyện" (logo + menu, giống trang gốc) ---------- */
  var CHECK_SVG = '<svg viewBox="0 0 512 512" width="24" height="24" fill="currentColor" aria-hidden="true"><path d="M256 512A256 256 0 1 0 256 0a256 256 0 1 0 0 512zM369 209L241 337c-9.4 9.4-24.6 9.4-33.9 0l-64-64c-9.4-9.4-9.4-24.6 0-33.9s24.6-9.4 33.9 0l47 47L335 175c9.4-9.4 24.6-9.4 33.9 0s9.4 24.6 0 33.9z"/></svg>';
  var CARET_SVG = '<svg viewBox="0 0 320 512" width="8" height="14" fill="currentColor" aria-hidden="true"><path d="M278.6 233.4c12.5 12.5 12.5 32.8 0 45.3l-160 160c-12.5 12.5-32.8 12.5-45.3 0s-12.5-32.8 0-45.3L210.7 256 73.4 118.6c-12.5-12.5-12.5-32.8 0-45.3s32.8-12.5 45.3 0l160 160z"/></svg>';

  function siteHeader() {
    var h = el('header', 'site-hdr');
    var c = el('div', 'site-hdr-inner');
    var logo = el('a', 'logo');
    logo.href = '#/';
    logo.appendChild(el('div', 'logo-img'));
    c.appendChild(logo);

    var left = el('div', 'nav-left');
    [['reward.svg', 'Khen thưởng'], ['inprocess.svg', 'Tiến độ']].forEach(function (x) {
      var a = el('span', 'nav-link');
      a.appendChild(img(IMG + x[0]));
      a.appendChild(document.createTextNode(x[1]));
      left.appendChild(a);
    });
    c.appendChild(left);

    var right = el('div', 'nav-right');
    [['icon-hoc-gioi.svg', 'Học giỏi', ''], ['icon-luyen.svg', 'Luyện thích', ' active'],
     ['icon-thi-hay.svg', 'Thi hay', ''], ['icon-game.svg', 'Chơi vui', '']].forEach(function (x) {
      var a = el('span', 'nav-tab' + x[2]);
      a.appendChild(img(IMG + x[0]));
      a.appendChild(el('span', null, x[1]));
      right.appendChild(a);
    });
    var bell = el('span', 'nav-bell');
    bell.appendChild(img(IMG + 'icon-notify.svg'));
    bell.appendChild(el('span', 'dot'));
    right.appendChild(bell);
    var user = el('div', 'user');
    var avaWrap = el('div', 'ava-wrap');
    var ava = el('div', 'ava');
    ava.appendChild(img(IMG + 'avatar.svg'));
    avaWrap.appendChild(ava);
    user.appendChild(avaWrap);
    var uText = el('div', 'u-text');
    uText.appendChild(el('div', 'u-name', USER_NAME));
    uText.appendChild(el('div', 'u-sub', USER_SUB));
    user.appendChild(uText);
    user.appendChild(img(IMG + 'icon-arrow-down.svg', 'u-caret'));
    right.appendChild(user);
    c.appendChild(right);
    h.appendChild(c);
    return h;
  }

  /* ---------- màn 1: Ôn luyện (cột trái: nhóm; bên phải: bảng đề) ---------- */
  function showList(group) {
    var pageEl = el('div', 'list-page');
    pageEl.appendChild(siteHeader());
    var main = el('div', 'list-main');
    var cont = el('div', 'list-container');
    var flex = el('div', 'list-flex');

    // cột trái
    var side = el('div', 'list-side');
    var box = el('div', 'subject');
    var subjBtn = el('button', 'subject-head');
    subjBtn.type = 'button';
    subjBtn.appendChild(el('div', 'tieu-de', 'Trạng Nguyên Tiếng Việt'));
    subjBtn.appendChild(el('div', 'subject-count', groups.length + ' kỳ thi'));
    box.appendChild(subjBtn);
    var items = el('div', 'subject-items');
    groups.forEach(function (g) {
      var it = el('button', 'subject-item' + (group && g.id === group.id ? ' active' : ''));
      it.type = 'button';
      var row = el('div', 'subject-item-row');
      if (group && g.id === group.id) { var caret = el('span', 'caret'); caret.innerHTML = CARET_SVG; row.appendChild(caret); }
      var name = el('div', 'subject-item-name', g.name); name.title = g.name;
      row.appendChild(name);
      it.appendChild(row);
      it.addEventListener('click', function () { location.hash = '#/nhom/' + g.id; });
      items.appendChild(it);
    });
    box.appendChild(items);
    side.appendChild(box);
    flex.appendChild(side);

    // bên phải
    var right = el('div', 'list-content');
    if (group) {
      var head = el('div', 'round-head');
      head.appendChild(img(IMG + 'yellow_l.svg', 'corner-l'));
      head.appendChild(img(IMG + 'yellow_r.svg', 'corner-r'));
      var tWrap = el('div', 'round-title-wrap');
      var t = el('div', 'round-title', group.name); t.title = group.name;
      tWrap.appendChild(t);
      head.appendChild(tWrap);
      head.appendChild(el('div', 'round-count', group.exams.length + ' vòng thi'));
      right.appendChild(head);

      var tableBox = el('div', 'round-table-box');
      var wrap = el('div', 'table-wrapper');
      var table = el('table', 'round-table');
      var thead = el('thead');
      var trh = el('tr');
      [['STT', 'c-stt'], ['Vòng thi', 'c-name'], ['Ngày mở', 'c-date'], ['Hoàn thành', 'c-done']].forEach(function (x) {
        trh.appendChild(el('th', x[1], x[0]));
      });
      thead.appendChild(trh);
      table.appendChild(thead);
      var tbody = el('tbody');
      group.exams.forEach(function (ex, i) {
        var st = examState(ex.id);
        var answered = Object.keys(st.answers).filter(function (k) { return isAnswered(st.answers[k]); }).length;
        var tr = el('tr');
        tr.appendChild(el('td', 'c-stt', String(i + 1)));
        tr.appendChild(el('td', 'c-name', ex.title));
        tr.appendChild(el('td', 'c-date', ex.date));
        var td = el('td', 'c-done');
        // Hoàn thành (dấu tích xanh) = đã nộp bài VÀ đã làm hết các câu.
        // Nộp khi còn câu bỏ trống (bấm nộp sớm hoặc hết giờ tự nộp) -> chỉ ghi "Đã nộp x/y".
        var total = st.total || ex.questions.length;
        var doneCount = st.answered !== undefined ? st.answered : answered;
        if (st.completed || (st.done && doneCount >= total)) {
          var ok = el('div', 'done-ic'); ok.innerHTML = CHECK_SVG; ok.title = 'Đã hoàn thành';
          td.appendChild(ok);
        } else if (st.done) {
          var sub = el('span', 'submitted-txt', 'Đã nộp ' + doneCount + '/' + total);
          sub.title = st.timeUp ? 'Hết giờ, bài tự nộp' : 'Đã nộp bài nhưng còn câu chưa làm';
          td.appendChild(sub);
        } else if (st.endAt && answered > 0) {
          td.appendChild(el('span', 'doing-txt', answered + '/' + ex.questions.length));
        }
        tr.appendChild(td);
        tr.addEventListener('click', function () { location.hash = '#/thi/' + ex.id; });
        tbody.appendChild(tr);
      });
      table.appendChild(tbody);
      wrap.appendChild(table);
      tableBox.appendChild(wrap);
      right.appendChild(tableBox);
    } else {
      right.appendChild(el('div', 'empty', 'Chưa có đề nào. Hãy chạy tools/build-data.ps1 để tạo dữ liệu.'));
    }
    flex.appendChild(right);
    cont.appendChild(flex);
    main.appendChild(cont);
    pageEl.appendChild(main);
    app.appendChild(pageEl);
  }

  /* ---------- màn 2: làm bài ---------- */
  function showExam(exam) {
    var st = examState(exam.id);
    var now = Date.now();
    // Làm lại đề đã nộp, hoặc lượt làm cũ đã hết giờ: bắt đầu lượt mới.
    if (st.done || !st.endAt || st.endAt <= now) {
      st.done = false;            // bắt đầu lượt làm mới (dấu tích "completed" của lượt trước vẫn giữ)
      st.answers = {};
      st.endAt = now + EXAM_MINUTES * 60 * 1000;
      saveState(state);
    } else if (st.endAt - now > EXAM_MINUTES * 60 * 1000) {
      // lượt làm dở bắt đầu khi còn quy định 60 phút: giới hạn lại theo thời gian mới
      st.endAt = now + EXAM_MINUTES * 60 * 1000;
      saveState(state);
    }
    var qs = exam.questions;
    var pages = [];
    var page = 0;
    var finished = false;

    var pageEl = el('div', 'page');
    pageEl.appendChild(header('#/nhom/' + exam.group, exam.groupName, exam.title));
    var cont = el('div', 'container');
    var layout = el('div', 'layout');
    var main = el('div', 'main-col');
    var paper = el('div', 'paper');
    var list = el('div', 'q-list');
    paper.appendChild(list);
    var pager = el('div', 'pager');
    main.appendChild(paper);
    main.appendChild(pager);

    /* cột phải: đồng hồ + lưới số câu + nộp bài */
    var sideWrap = el('div', 'side-wrap');
    var side = el('div', 'side');
    var tBox = el('div', 'timer-box');
    tBox.appendChild(el('div', 'ic-time'));
    var tText = el('div', 'timer-text');
    tText.appendChild(el('div', 'timer-label', 'Còn lại'));
    var timerEl = el('div', 'timer', '00 : 00 : 00');
    tText.appendChild(timerEl);
    tBox.appendChild(tText);
    side.appendChild(tBox);

    var qgrid = el('div', 'qgrid' + (qs.length > 30 ? ' many' : ''));
    var qBtns = qs.map(function (q, i) {
      var b = el('button', 'qnum', String(qNum(q, i)));
      b.type = 'button';
      b.addEventListener('click', function () { goToQuestion(i); });
      qgrid.appendChild(b);
      return b;
    });
    side.appendChild(qgrid);
    var subRow = el('div', 'submit-row');
    var submit = el('button', 'btn-red');
    submit.type = 'button';
    submit.appendChild(el('div', 'ic-gradua'));
    submit.appendChild(document.createTextNode('Nộp bài'));
    submit.addEventListener('click', confirmSubmit);
    subRow.appendChild(submit);
    side.appendChild(subRow);
    sideWrap.appendChild(side);

    layout.appendChild(main);
    layout.appendChild(sideWrap);
    cont.appendChild(layout);
    pageEl.appendChild(cont);
    app.appendChild(pageEl);

    /* dựng 1 câu hỏi theo cấu trúc trang gốc */
    function buildQuestion(q, idx) {
      var box = el('div', 'q');
      box.dataset.idx = idx;
      box.appendChild(el('p', 'q-title', 'Câu hỏi ' + qNum(q, idx)));
      if (q.text) box.appendChild(el('h3', 'q-text', q.text));
      (q.images || []).forEach(function (src) { box.appendChild(img(src, 'q-img')); });

      var body = el('div', 'q-body');
      var cur = st.answers[idx];
      if (q.type === 'mc') {
        var hasImg = q.options.some(function (o) { return o.images && o.images.length; });
        var short = q.options.every(function (o) { return o.text.length <= 30; });
        var opts = el('div', 'opts' + (hasImg ? ' imgs' : short ? ' two' : ''));
        q.options.forEach(function (o) {
          var id = 'q' + idx + '_' + o.key;
          var wrap = el('div', 'opt' + (o.images && o.images.length ? ' has-img' : ''));
          var inp = el('input');
          inp.type = 'radio'; inp.name = 'q' + idx; inp.value = o.key; inp.id = id;
          inp.checked = cur === o.key;
          inp.addEventListener('change', function () { setAnswer(idx, o.key); });
          var lab = el('label');
          lab.htmlFor = id;
          lab.appendChild(el('span', 'rd'));
          var ai = el('div', 'answer_img');
          ai.appendChild(el('div', null, o.key + '.'));
          if (o.text) ai.appendChild(el('span', 'txt', o.text));
          (o.images || []).forEach(function (src) { ai.appendChild(img(src)); });
          lab.appendChild(ai);
          wrap.appendChild(inp);
          wrap.appendChild(lab);
          opts.appendChild(wrap);
        });
        body.appendChild(opts);
      } else if (q.type === 'match' && q.left && q.right) {
        body.appendChild(buildMatch(q, idx, cur));
      } else {
        var inp2 = el('input', 'blank-input');
        inp2.type = 'text'; inp2.placeholder = 'Nhập đáp án'; inp2.autocomplete = 'off';
        inp2.value = cur || '';
        inp2.addEventListener('input', function () { setAnswer(idx, inp2.value); });
        body.appendChild(inp2);
      }
      box.appendChild(body);
      return box;
    }

    /* ---------- câu nối 2 cột (giống câu "Nối câu văn ở cột bên trái..." của trang gốc) ----------
       Bấm ô bên trái rồi bấm ô bên phải, hoặc kéo từ ô trái sang ô phải. Bấm vòng tròn bên phải để xoá.
       Đáp án lưu dạng "0-2|1-0" (chỉ số ô trái - chỉ số ô phải). */
    var matchRedraws = [];
    function parsePairs(v) {
      var p = {};
      String(v || '').split('|').forEach(function (s) {
        var m = s.match(/^(\d+)-(\d+)$/); if (m) p[m[1]] = +m[2];
      });
      return p;
    }
    function fillItem(box, it) {
      (it.images || []).forEach(function (src) { box.appendChild(img(src)); });
      if (it.text) box.appendChild(el('div', 'match-txt', it.text));
    }
    function buildMatch(q, idx, cur) {
      var SVG_NS = 'http://www.w3.org/2000/svg';
      var pairs = parsePairs(cur);
      var selected = null;
      var wrap = el('div', 'match');
      var colL = el('div', 'match-col match-left');
      var colR = el('div', 'match-col match-right');
      var svg = document.createElementNS(SVG_NS, 'svg');
      svg.setAttribute('class', 'match-lines');
      wrap.appendChild(colL); wrap.appendChild(colR); wrap.appendChild(svg);
      var lEls = [], rEls = [];

      q.left.forEach(function (it, i) {
        var c = el('div', 'match-item drag');
        var box = el('div', 'match-box'); fillItem(box, it);
        c.appendChild(box);
        c.appendChild(el('span', 'match-dot'));
        c.addEventListener('pointerdown', function (e) { startDrag(e, i); });
        colL.appendChild(c); lEls.push(c);
      });
      q.right.forEach(function (it, j) {
        var c = el('div', 'match-item drop');
        c.dataset.j = j;
        var ring = el('span', 'match-ring');
        ring.title = 'Xóa lựa chọn';
        ring.addEventListener('click', function (e) { e.stopPropagation(); unlinkRight(j); });
        c.appendChild(ring);
        var box = el('div', 'match-box'); fillItem(box, it);
        c.appendChild(box);
        c.addEventListener('click', function () { connect(j); });
        colR.appendChild(c); rEls.push(c);
      });
      wrap.querySelectorAll('img').forEach(function (im) { im.addEventListener('load', draw); });

      function connect(j) {
        if (finished || selected === null) return;
        Object.keys(pairs).forEach(function (k) { if (pairs[k] === j) delete pairs[k]; });
        pairs[selected] = j;
        selected = null;
        save();
      }
      function unlinkRight(j) {
        if (finished) return;
        Object.keys(pairs).forEach(function (k) { if (pairs[k] === j) delete pairs[k]; });
        save();
      }
      function save() {
        setAnswer(idx, Object.keys(pairs).map(function (k) { return k + '-' + pairs[k]; }).join('|'));
        refresh();
      }
      function refresh() {
        lEls.forEach(function (c, i) {
          c.classList.toggle('selected', selected === i);
          c.classList.toggle('linked', pairs[i] !== undefined);
        });
        rEls.forEach(function (c, j) {
          var used = Object.keys(pairs).some(function (k) { return pairs[k] === j; });
          c.classList.toggle('linked', used);
        });
        draw();
      }
      function center(elm, base) {
        var r = elm.getBoundingClientRect();
        return { x: r.left + r.width / 2 - base.left, y: r.top + r.height / 2 - base.top };
      }
      function line(a, b, cls) {
        var l = document.createElementNS(SVG_NS, 'line');
        l.setAttribute('x1', a.x); l.setAttribute('y1', a.y); l.setAttribute('x2', b.x); l.setAttribute('y2', b.y);
        l.setAttribute('class', cls);
        l.setAttribute('stroke', '#2D96E4');
        l.setAttribute('stroke-width', '3');
        l.setAttribute('stroke-linecap', 'round');
        svg.appendChild(l);
      }
      var temp = null;   // đường tạm khi đang kéo
      function draw() {
        if (!wrap.isConnected) return;
        var base = wrap.getBoundingClientRect();
        svg.setAttribute('width', base.width); svg.setAttribute('height', base.height);
        while (svg.firstChild) svg.removeChild(svg.firstChild);
        Object.keys(pairs).forEach(function (k) {
          if (!lEls[k] || !rEls[pairs[k]]) return;
          line(center(lEls[k].querySelector('.match-dot'), base), center(rEls[pairs[k]].querySelector('.match-ring'), base), 'ln');
        });
        if (temp) line(temp.a, temp.b, 'ln tmp');
      }
      function startDrag(e, i) {
        if (finished) return;
        e.preventDefault();
        var wasSelected = selected === i;
        selected = i; refresh();
        var sx = e.clientX, sy = e.clientY, moved = false;
        function move(ev) {
          if (Math.abs(ev.clientX - sx) + Math.abs(ev.clientY - sy) > 6) moved = true;
          if (!moved) return;
          var base = wrap.getBoundingClientRect();
          temp = { a: center(lEls[i].querySelector('.match-dot'), base), b: { x: ev.clientX - base.left, y: ev.clientY - base.top } };
          draw();
        }
        function up(ev) {
          document.removeEventListener('pointermove', move);
          document.removeEventListener('pointerup', up);
          temp = null;
          var hit = document.elementFromPoint(ev.clientX, ev.clientY);
          var drop = hit && hit.closest ? hit.closest('.match-item.drop') : null;
          if (moved && drop && wrap.contains(drop)) { connect(+drop.dataset.j); return; }
          if (moved || wasSelected) selected = null;   // kéo ra chỗ trống, hoặc bấm lại ô đang chọn = bỏ chọn
          refresh();
        }
        document.addEventListener('pointermove', move);
        document.addEventListener('pointerup', up);
      }
      matchRedraws.push(draw);
      setTimeout(refresh, 0);
      return wrap;
    }

    function setAnswer(idx, val) {
      if (finished) return;
      if (isAnswered(val)) st.answers[idx] = val; else delete st.answers[idx];
      saveState(state);
      refreshGrid();
    }
    function refreshGrid() {
      qBtns.forEach(function (b, i) { b.classList.toggle('answered', isAnswered(st.answers[i])); });
    }

    /* chia trang cố định: QUESTIONS_PER_PAGE câu mỗi trang */
    for (var s = 0; s < qs.length; s += QUESTIONS_PER_PAGE) {
      var chunk = [];
      for (var k = s; k < Math.min(s + QUESTIONS_PER_PAGE, qs.length); k++) chunk.push(k);
      pages.push(chunk);
    }

    function pagerButton(label, enabled, left, onClick) {
      var b = el('button', 'pbtn');
      b.type = 'button';
      b.disabled = !enabled;
      // trang gốc: nút mờ dùng disabled_arrow_left, nút đỏ dùng tnv_arrow_r (lật ngang khi trỏ trái)
      var icon = img(IMG + (enabled ? 'tnv_arrow_r.svg' : 'disabled_arrow_left.svg'), left ? 'ic-l' : 'ic-r');
      if ((left && enabled) || (!left && !enabled)) icon.classList.add('flip');
      if (left) { b.appendChild(icon); b.appendChild(document.createTextNode(label)); }
      else { b.appendChild(document.createTextNode(label)); b.appendChild(icon); }
      if (enabled) b.addEventListener('click', onClick);
      return b;
    }

    function renderPage(scrollTo) {
      list.innerHTML = '';
      matchRedraws = [];
      pages[page].forEach(function (i) { list.appendChild(buildQuestion(qs[i], i)); });
      pager.innerHTML = '';
      pager.appendChild(pagerButton('Trang trước', page > 0, true, function () { page--; renderPage(); }));
      pager.appendChild(el('div', 'pnum', String(page + 1)));
      pager.appendChild(pagerButton('Trang sau', page < pages.length - 1, false, function () { page++; renderPage(); }));
      refreshGrid();
      if (scrollTo === undefined) window.scrollTo(0, 0);
      else scrollToQuestion(scrollTo, false);
    }

    function scrollToQuestion(i, smooth) {
      var t = list.querySelector('[data-idx="' + i + '"]');
      if (!t) return;
      var y = t.getBoundingClientRect().top + window.pageYOffset - 16;
      window.scrollTo({ top: Math.max(0, y), behavior: smooth ? 'smooth' : 'auto' });
      t.classList.remove('flash');
      void t.offsetWidth;
      t.classList.add('flash');
    }

    function goToQuestion(i) {
      var target = page;
      pages.forEach(function (p, pi) { if (p.indexOf(i) >= 0) target = pi; });
      if (target === page) { scrollToQuestion(i, true); return; }
      page = target;
      renderPage(i);
    }

    /* đồng hồ */
    function tick() {
      var left = Math.round((st.endAt - Date.now()) / 1000);
      timerEl.textContent = left > 0 ? fmt(left) : 'Hết giờ!';
      if (left <= 0 && !finished) doSubmit(true);
    }
    var timerId = setInterval(tick, 500);
    function redrawMatches() { matchRedraws.forEach(function (f) { f(); }); }
    window.addEventListener('resize', redrawMatches);
    cleanup = function () { clearInterval(timerId); window.removeEventListener('resize', redrawMatches); };

    /* hộp thoại theo kiểu trang gốc */
    function dialog(title, msgNode, buttons) {
      var ov = el('div', 'overlay');
      var d = el('div', 'dialog');
      d.appendChild(el('h2', null, title));
      var m = el('div', 'msg');
      if (typeof msgNode === 'string') m.textContent = msgNode; else m.appendChild(msgNode);
      d.appendChild(m);
      var row = el('div', 'row' + (buttons.length === 1 ? ' one' : ''));
      buttons.forEach(function (b) {
        var btn = el('button', b.fill ? 'btn-red' : 'btn-outline');
        btn.type = 'button';
        if (b.icon) btn.appendChild(el('div', b.icon));
        btn.appendChild(document.createTextNode(b.label));
        btn.addEventListener('click', function () { document.body.removeChild(ov); if (b.fn) b.fn(); });
        row.appendChild(btn);
      });
      d.appendChild(row); ov.appendChild(d); document.body.appendChild(ov);
    }
    function answeredCount() {
      return qs.filter(function (q, i) { return isAnswered(st.answers[i]); }).length;
    }
    function confirmSubmit() {
      var left = qs.length - answeredCount();
      var msg = document.createDocumentFragment();
      if (left > 0) {
        msg.appendChild(document.createTextNode('Hiện tại còn '));
        msg.appendChild(el('b', null, String(left)));
        msg.appendChild(document.createTextNode(' câu hỏi chưa hoàn thành. Bạn có muốn tiếp tục nộp bài không?'));
      } else {
        msg.appendChild(document.createTextNode('Bạn đã hoàn thành tất cả câu hỏi. Bạn có muốn nộp bài không?'));
      }
      dialog('Nộp bài', msg, [
        { label: 'Hủy', icon: 'ic-close' },
        { label: 'Nộp bài', fill: true, icon: 'ic-gradua', fn: function () { doSubmit(false); } }
      ]);
    }
    function doSubmit(timeUp) {
      finished = true;
      st.done = true; st.doneAt = Date.now();
      st.answered = answeredCount(); st.total = qs.length; st.timeUp = !!timeUp;
      if (st.answered >= st.total) st.completed = true;   // đã từng làm hết và nộp -> giữ dấu tích
      saveState(state);
      submit.disabled = true;
      dialog(timeUp ? 'Hết giờ!' : 'Nộp bài thành công',
        'Bạn đã trả lời ' + answeredCount() + '/' + qs.length + ' câu hỏi. Đề này đã được đánh dấu hoàn thành.',
        [{ label: 'Quay lại danh sách', fill: true, fn: function () { location.hash = '#/nhom/' + exam.group; } }]);
    }

    tick();
    renderPage();
  }

  route();
})();
