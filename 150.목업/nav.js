/* ================================================================
   목업 공용 내비게이션 — 표준판
   화면이 늘면 탭바·레일을 파일마다 복사할 수 없다. 여기 한 곳에 두고
   각 html은 자리만 적는다:
     폰 하단 탭바   <div class="ptabbar" data-ptab="탭이름"></div>
     콘솔 상단 메뉴 <div class="menu" data-bcmenu="200"></div>
     사이드바      <div class="sidebar" data-nav="900"></div>
   왼쪽 화면 레일은 모든 페이지에 자동 주입되고 현재 화면을 강조한다.

   ★ 프로젝트가 갈아끼우는 것은 [1] 데이터 구역뿐이다.
     [2] 엔진 구역은 고치지 않는다 (모든 프로젝트 공통).
   ================================================================ */

/* ───────────────── [1] 데이터 구역 — 프로젝트마다 여기만 교체 ── */

/* 프로젝트 이름 — 레일 머리와 저장 키에 쓰인다 */
const PROJECT = {name:'그라인드라이프',mark:'G'};
const PTABS=[], BC_MENU=[], BO_NAV=[];
const RAIL=[
 [
  "수집 에이전트",
  [
   [
    "101",
    "수집 가동 현황"
   ],
   [
    "102",
    "출처와 이용 범위"
   ],
   [
    "103",
    "수집 구간과 누락 대조"
   ],
   [
    "104",
    "원문 판본 비교"
   ]
  ]
 ],
 [
  "업무 서버",
  [
   [
    "201",
    "종합관제와 에이전트"
   ],
   [
    "202",
    "수집 데이터와 AI 판단"
   ],
   [
    "203",
    "이벤트 정의와 발생 이력"
   ],
   [
    "204",
    "EMQX와 알림 전달"
   ],
   [
    "205",
    "시스템 운영과 장애 이력"
   ]
  ]
 ],
 [
  "라이브 챗봇",
  [
   [
    "301",
    "방송 연결"
   ],
   [
    "302",
    "라이브 운영 데스크"
   ],
   [
    "303",
    "실시간 채팅과 조치"
   ],
   [
    "304",
    "질문과 음성 답변"
   ],
   [
    "305",
    "입장 인사와 후원"
   ],
   [
    "306",
    "출석"
   ],
   [
    "307",
    "이벤트와 당첨 발표"
   ],
   [
    "308",
    "경제지표와 FOMC"
   ],
   [
    "309",
    "제휴사 할인정보"
   ],
   [
    "310",
    "긴급속보"
   ],
   [
    "311",
    "거래시간과 휴장"
   ],
   [
    "312",
    "공지사항"
   ],
   [
    "313",
    "종목 시세와 고저점 돌파"
   ]
  ]
 ],
 [
  "직원 인트라넷",
  [
   [
    "계정과 협업",
    [
     [
      "401",
      "직원 로그인"
     ],
     [
      "402",
      "초대 수락과 계정 복구"
     ],
     [
      "403",
      "관리자 추가 인증"
     ],
     [
      "404",
      "직무별 홈과 오늘 할 일"
     ],
     [
      "405",
      "직원 승인과 접근 관리"
     ],
     [
      "406",
      "업무 요청과 인수인계"
     ],
     [
      "407",
      "공지와 사내 자료"
     ],
     [
      "408",
      "자료 열람"
     ],
     [
      "409",
      "순차 결재"
     ],
     [
      "410",
      "팀 캘린더"
     ],
     [
      "411",
      "방송 준비와 진행표"
     ],
     [
      "412",
      "사내 연락처"
     ]
    ]
   ],
   [
    "영상과 고객",
    [
     [
      "413",
      "콘텐츠 보드"
     ],
     [
      "414",
      "편집본 검수"
     ],
     [
      "415",
      "게시 확인과 쇼츠 의뢰"
     ],
     [
      "416",
      "고객과 체험 신청"
     ],
     [
      "417",
      "홈페이지 고객 가입 심사"
     ],
     [
      "418",
      "표준답변과 품질 평가"
     ],
     [
      "419",
      "문의함과 답변"
     ]
    ]
   ],
   [
    "방송 관리",
    [
     [
      "420",
      "채널별 봇 설정"
     ],
     [
      "421",
      "방송 공지 관리"
     ],
     [
      "422",
      "제휴 계약과 할인 검수"
     ],
     [
      "423",
      "지표와 속보 승인"
     ],
     [
      "424",
      "이벤트 발표 내역"
     ],
     [
      "425",
      "경품 지급"
     ],
     [
      "426",
      "종목 감시 설정"
     ]
    ]
   ],
   [
    "재무와 인사",
    [
     [
      "427",
      "경비 신청과 심사"
     ],
     [
      "428",
      "지급과 전표 대조"
     ],
     [
      "429",
      "제휴 정산"
     ],
     [
      "430",
      "구독과 월별 비용"
     ],
     [
      "431",
      "장비 보유와 이동"
     ],
     [
      "432",
      "입퇴사와 근로계약"
     ],
     [
      "433",
      "근무와 급여 명세"
     ],
     [
      "434",
      "휴가와 연차"
     ],
     [
      "435",
      "개인 평가와 이의"
     ]
    ]
   ],
   [
    "경영과 운영",
    [
     [
      "436",
      "주간 경영 요약"
     ],
     [
      "437",
      "부문별 실적"
     ],
     [
      "438",
      "KPI와 월목표"
     ],
     [
      "439",
      "제작비 예산과 전망"
     ],
     [
      "440",
      "장애 신고와 조치"
     ],
     [
      "441",
      "운영 관리"
     ],
     [
      "442",
      "비용 한도와 인증 만료"
     ],
     [
      "443",
      "발행 중지 관리"
     ],
     [
      "444",
      "자료 보관 검토"
     ],
     [
      "445",
      "복원 시험 결과"
     ]
    ]
   ]
  ]
 ]
];

/* ───────────────── [2] 엔진 구역 — 수정하지 않는다 ─────────── */

function renderPtab(el) {
  const cur = el.dataset.ptab;
  const bdg = el.dataset.badge;            // 예: data-badge="목록:9"
  const [bTab, bVal] = bdg ? bdg.split(':') : [null, null];
  el.innerHTML = PTABS.map(([name, ic, href]) => {
    const on = name === cur ? ' class="on"' : '';
    const badge = name === bTab ? `<span class="bdg">${bVal}</span>` : '';
    return `<a${on} href="${href}.html"><span class="tic">${ic}</span><span class="n">${name}${badge}</span></a>`;
  }).join('');
}

function renderMenu(el) {
  const cur = el.dataset.bcmenu;
  el.innerHTML = BC_MENU.map(([id, name]) =>
    `<a${id === cur ? ' class="on"' : ''} href="${id}.html">${name}</a>`).join('');
}

function renderSidebar(el) {
  const cur = el.dataset.nav;
  let html = '';
  for (const [grp, items] of BO_NAV) {
    html += `<div class="grp">${grp}</div><nav class="nav">`;
    for (const [id, ic, name] of items) {
      html += `<a${id === cur ? ' class="on"' : ''} href="${id}.html"><span class="ic">${ic}</span>${name}</a>`;
    }
    html += '</nav>';
  }
  el.innerHTML = html;
}

document.querySelectorAll('.ptabbar[data-ptab]').forEach(renderPtab);
document.querySelectorAll('.menu[data-bcmenu]').forEach(renderMenu);
document.querySelectorAll('.sidebar[data-nav]').forEach(renderSidebar);

/* 왼쪽 화면 레일 — 접이식(그룹 클릭으로 접고 펼침), 펼침·스크롤 상태는
   sessionStorage에 남아 페이지를 오가도 유지되고, 현재 화면이 든 그룹은
   몇 단이든 강제로 펼친다. */
(function buildRail() {
  const KEY_OPEN = PROJECT.name + '-rail-open';
  const KEY_SCROLL = PROJECT.name + '-rail-scroll';
  const cur = (location.pathname.split('/').pop() || 'index.html').replace(/\.html$/i, '');
  const rail = document.createElement('nav');
  rail.className = 'siterail';

  let openSet;
  try { openSet = new Set(JSON.parse(sessionStorage.getItem(KEY_OPEN) || '[]')); }
  catch (e) { openSet = new Set(); }

  function renderGroup(grp, items, depth) {
    const isSuper = items.length > 0 && Array.isArray(items[0][1]);
    const hasCur = isSuper
      ? items.some(([, sub]) => sub.some(([id]) => id === cur))
      : items.some(([id]) => id === cur);
    if (hasCur) openSet.add(grp);
    const open = openSet.has(grp);
    const cnt = isSuper ? items.reduce((n, [, sub]) => n + sub.length, 0) : items.length;
    let html = `<div class="g d${depth}${open ? ' open' : ''}" data-g="${grp}"><span class="car">${open ? '▾' : '▸'}</span>${grp}<span class="cnt">${cnt}</span></div>`;
    html += `<div class="gp${open ? '' : ' closed'}">`;
    if (isSuper) {
      for (const [sub, subitems] of items) html += renderGroup(sub, subitems, depth + 1);
    } else {
      for (const [id, name] of items) {
        const on = id === cur ? ' class="on"' : '';
        const nm = name.replace(' ★', ' <span class="star">★</span>');
        html += `<a${on} href="${id}.html"><span class="no">${id}</span><span>${nm}</span></a>`;
      }
    }
    html += '</div>';
    return html;
  }

  let html = `<div class="brand2"><span class="lg">${PROJECT.mark}</span>${PROJECT.name} 목업</div>`;
  html += '<a class="idx" href="index.html">▦ 전체 목록</a>';
  for (const [grp, items] of RAIL) html += renderGroup(grp, items, 0);
  rail.innerHTML = html;
  document.body.appendChild(rail);
  document.body.classList.add('with-rail');

  sessionStorage.setItem(KEY_OPEN, JSON.stringify([...openSet]));
  rail.querySelectorAll('.g').forEach(g => g.addEventListener('click', () => {
    const nowOpen = !g.nextElementSibling.classList.toggle('closed');
    g.classList.toggle('open', nowOpen);
    g.querySelector('.car').textContent = nowOpen ? '▾' : '▸';
    if (nowOpen) openSet.add(g.dataset.g); else openSet.delete(g.dataset.g);
    sessionStorage.setItem(KEY_OPEN, JSON.stringify([...openSet]));
  }));

  const saved = sessionStorage.getItem(KEY_SCROLL);
  if (saved !== null) {
    rail.scrollTop = parseInt(saved, 10) || 0;
  } else {
    const on = rail.querySelector('a.on');
    if (on) on.scrollIntoView({ block: 'center' });
  }
  rail.addEventListener('scroll', () => {
    sessionStorage.setItem(KEY_SCROLL, String(rail.scrollTop));
  });
})();
