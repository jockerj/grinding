(()=>{
'use strict'
const $=s=>document.querySelector(s), root=$('#desk'), id=root.dataset.page, n=+id, D=screens, d=D[id], live=n>=302&&n<=313
if(n>=201&&n<=205&&location.search!=='?review')return
if(location.search!=='?review')[["종합관제와 에이전트","예정 대수와 미구동·응답 중단·인증 장애 대조"],["수집 데이터와 AI 판단","원문·판정 근거·미발생 이력과 프롬프트 관리"],["이벤트 정의와 발생 이력","조건 등록·버전 관리·과거 자료 테스트"],["EMQX와 알림 전달","토픽 발행·수신 확인·실패 재처리"],["시스템 운영과 장애 이력","경고·복구·예약 점검·서버 로그"]].forEach(([name,goal],i)=>Object.assign(D[201+i],{name,goal}))
const esc=v=>String(v??'').replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;')
const link=(k,label=D[k].name,cls='')=>'<a data-nid="to-'+k+'" class="'+cls+'" href="'+k+'.html">'+label+'</a>'
const btn=(k,label,c='')=>'<button type="button" class="'+c+'" data-nid="sc'+id+'-'+k+'" data-do="'+k+'">'+label+'</button>'
const mod=k=>RAIL[+k[0]-1][0],clock=()=>new Date().toTimeString().slice(0,8)
const top='<header>'+btn('menu','☰')+'<a href="index.html">그라인드라이프</a>　/　'+(d?mod(id)+'　/　SC-'+id:'화면 탐색')+'<span class="grow"></span><small>모의 데이터</small>'+(d?'<select aria-label="상황" data-nid="scenario" id="mode"><option>정상</option><option>권한 없음</option><option>결과 미확인</option><option>충돌</option><option>빈 목록</option></select>'+btn('reset','초기화'):'')+'</header>'
root.onclick=e=>{let el=e.target.closest('[data-do]');if(!el)return
let k=el.dataset.do
if(k==='menu')return document.body.classList.toggle('toggle')
if(!d){$('#group').value=k;return catalog()}
act(k)}
if(!d){
root.innerHTML=top+'<article><small>GRIND LIFE　 /　 DESIGN REVIEW</small><h1>업무 화면 둘러보기</h1><p>4개 모듈 · 67개 화면 · 119개 스토리　　화면에서 Alt + 클릭으로 검토 의견을 남기세요.</p><div class="tiles">'+RAIL.map(([m],i)=>link([101,201,312,404][i],'<small>0'+(i+1)+'　 /　 '+[4,5,13,45][i]+'개 화면</small><h2>'+m+' ↗</h2>'+['장비 가동 현황','에이전트 종합관제','채팅과 공지 송출','오늘 할 일'][i])).join('')+'</div><div class="line"><input id="find" placeholder="화면 번호, 이름, 업무 검색"><select id="group"><option value="">전체 모듈</option>'+RAIL.map(([m],i)=>'<option value="'+(i+1)+'">'+m+'</option>').join('')+'</select></div><section id="catalog"></section></article>'
$('#find').oninput=$('#group').onchange=catalog;catalog();return}
function catalog(){$('#catalog').innerHTML=Object.entries(D).filter(([k,v])=>k.startsWith($('#group').value)&&(k+v.name+v.goal+v.tasks.map(t=>t.title)).toLowerCase().includes($('#find').value.toLowerCase())).map(([k,v])=>link(k,'<small>'+k+'</small><b>'+v.name+'</b><span>'+v.goal+'</span><small>'+v.tasks.length+'건　 →</small>')).join('')||'<p>조건에 맞는 화면이 없습니다.</p>'}
const key='gl-preview-150', S=JSON.parse(sessionStorage.getItem(key)||'{}')
const save=()=>sessionStorage.setItem(key,JSON.stringify(S))
const P=S[id]??={rows:{},i:0}, tasks=d.tasks, ops=tasks.flatMap(t=>t.buttons.map(label=>({...t,label})))
const chat=S.chat??=[['봄비','오늘 개장 시간은요?','20:58'],['윤슬','퇴근하고 바로 왔어요!','20:59'],['달빛','지표 발표가 기다려지네요.','21:00'],['도담','오늘 일정도 부탁드립니다.','21:01'],['산들','첫 방송 참여합니다 👋','21:02'],['하늘','공지 확인했습니다!','21:03']]
const name=()=>d.titles[P.i],row=()=>P.rows[P.i]??={history:[],info:d.info[0],state:d.info[1]}
const notices=['서로 존중하는 채팅 문화를 지켜주세요. 광고와 도배는 삼가 주세요.','오늘 밤 10시 30분, 미국 경제지표 발표를 함께 확인합니다.','운영진은 개인 메시지로 입금을 요청하지 않습니다. 사칭 계정에 주의하세요.']
function example(){return {
101:'인증 정상 · 개발 DB 48건 저장 · EMQX 연결 · 미수신 2건',102:'읽기 전용 계정 REF-01 · 본문 수집',103:'첫 연결일 기준 최근 14일 · 마지막 저장 17번',104:'1판 → 2판  /  '+['발표 21시 → 22시','열람 가능 → 삭제 확인','10% → 20%'][P.i],
201:'요청 R-203 · 지연 3건 · 마지막 성공 20시 57분',202:'기사 2판 · 이전 수치 정정 · 검토자 확인 필요',203:'이번 주 라이브에서 체험 신청 방법을 안내합니다.',204:'승인본 2판 · 전송키 TX-002',205:'담당자가 확인한 뒤 이 채널로 답변드리겠습니다.',
301:'방송 GL-'+(101+P.i)+' · 채팅 읽기 및 작성 가능',302:'오늘 라이브 운영을 시작합니다.',303:chat[P.i]?.[1],304:['정규장 개장은 09시입니다.','체험 기간은 7일입니다.','22시 30분에 발표됩니다.'][P.i],305:name()+'님, 어서 오세요!',306:'방송당 1회 · 포인트 10점',
307:'응모 명단　봄비 · 윤슬 · 달빛',308:['미국 CPI 실제 3.2% · 예상 3.1%','FOMC 실제 4.5% · 예상 4.5%','실업률 실제 4.1% · 예상 4.0%'][P.i],309:name()+'  /  '+['GL20','EDU10','FIRST15'][P.i],310:'[속보] '+name(),311:['한국 정규장 09:00~15:30 KST','미국 정규장 09:30~16:00 ET','홍콩 거래소 오늘 휴장'][P.i],312:S[421]?.rows[P.i]?.published||notices[P.i],313:name()+' · 현재가 '+[20990,6020,2540][P.i],
401:'체험 계정으로 본인 확인을 모의합니다.',402:'초대 링크 유효 · 인증 수단 재설정 모의',403:'인증 앱 승인 모의 · 직원 관리로 복귀',404:'오늘 18시까지 처리',405:'직무와 채널 접근 범위 확인',406:'오프닝 자료를 정리해 검토자에게 전달',407:'진행 전 자료 판본을 확인합니다.',408:S[407]?.rows[P.i]?.text||'진행 전 자료 판본을 확인합니다.',409:'1차 팀장 → 2차 대표',410:'스튜디오 A · 14:00~16:00',411:'진행표와 발표 자료 확인',412:'팀 메신저로 인계 가능',413:'원본 A01 · 대본 2판 · 내일 17시',414:'00:32 자막 수정 요청',415:'https://example.org/video/01',416:'내일 10시 체험 안내',417:'신청 정보 일치',418:'신청 내역에서 처리 상태를 확인하세요.',419:'담당자가 신청 내역을 확인 중입니다.',420:'채널별 인사 기능',421:notices[P.i],422:'이번 달 말까지 · 중복 할인 제외',423:'원문 2판과 수치 일치',424:'마감 3명 · 당첨 윤슬 · 발표 확인',425:'지급 증거 REF-24',426:'기준가 21000 · 고점',
427:'촬영 이동 · 영수증 첨부 확인',428:'지급 확인증 PAY-01',429:'순매출 48만원 · 입금 47만원 · 차액 1만원',430:'다음 달 1일 갱신 · 증빙 미첨부',431:'담당 한결 · 실물 확인',432:'계약서와 인계서 확인',433:'본인 근무 160시간 · 명세 1건',434:'개인 일정',435:'납기 준수율 95% · 면담 완료',436:['조회수 12,480회','납기 준수 19 / 20','문의 해결 42 / 48'][P.i],437:['전월 10000 → 이번 달 12480','납기 19 / 20 · 95%','평균 응답 4분 · 전환 12 / 48','매출 500만원 · 환불 20만원 · 비용 300만원','성공 998 / 1000 · 99.8%'][P.i],438:'실적 ÷ 목표 × 100 · 미달 시 담당자 배정',439:'승인 예산 300만원 · 집행 180만원',440:'작업 R-021 · 지연 3건',441:'실행 021 · 누락 18~23번',442:'사용 7800 / 10000 · 갱신 담당 운영팀',443:'오류 확인 중 · 재개 전 대조 필요',444:'보관 목적과 기한 확인 · 파기 보류',445:'원본 1200건 · 복원 1199건 · 1건 불일치'}[id]}
let mode='정상',msg='',filter='',role='전체 역할'
const roles=['전체 역할',...new Set(tasks.flatMap(t=>t.roles))]
const field=(k,label,val,type='text')=>'<label>'+label+'<input data-nid="field-'+k+'" id="'+k+'" type="'+type+'" value="'+esc(val)+'"></label>'
const tabs=['데스크','채팅 조치','질문·음성','입장 인사','출석','이벤트','경제지표','제휴 할인','긴급속보','거래시간','공지사항','시세 감시']
const status=()=>S.off?'연결 종료':'LIVE'
function feed(){
return '<aside><div class="line"><h2>실시간 채팅</h2><span class="grow"></span><em>'+status()+'</em></div><p>'+esc(S.channel||'그라인더스 마켓')+'　·　<span id="clock">'+clock()+'</span></p><div id="feed">'+chat.map(([u,m,t],i)=>'<div class="bubble"><i style="--h:'+((i*71+150)%360)+'">'+esc(u[0])+'</i><div><b>'+esc(u)+'</b>　<small>'+t+'</small><br>'+esc(S.hidden?.[i]?'숨김 처리됨':m)+'</div></div>').join('')+'</div><div class="line"><input data-nid="chat-input" id="chat" placeholder="채팅 메시지 입력" value="'+esc(S.draft)+'">'+btn('chat','전송','primary')+'</div></aside>'}
function serverInbox(){
if(![308,310,313].includes(n))return ''
const server=JSON.parse(sessionStorage.getItem('gl-supervisor-v1')||'null')
if(!server)return ''
const alerts=server.messages.filter(m=>{
if(m.state!=='수신 확인'||m.to!=='챗봇')return false
const source=server.events.find(e=>e.key===m.ev)?.rule.src
return (source==='종목 시세'?313:source==='경제지표'?308:310)===n})
if(!alerts.length)return ''
return '<details open><summary>업무서버 수신 알림 · '+alerts.length+'건</summary>'+alerts.map(m=>'<p><b>'+esc(m.title)+'</b>　'+esc(m.key)+'<br>'+esc(m.body)+'<br><small>'+esc(m.topic)+' · 운영자 확인용 · 방송 미송출</small></p>').join('')+'</details>'
}
function draw(){
const r=row(),i=P.i
root.innerHTML=top+'<article>'+(live?'<div class="split">'+feed()+'<section><nav>'+tabs.map((t,j)=>link(j+302,t,n===302+j?'active':'')).join('')+'</nav>':'<section>')+
'<div class="line"><h1 data-nid="sc'+id+'-title">'+d.name+'</h1><span class="grow"></span>'+btn('refresh','↻ 조회')+'</div>'+
'<select aria-label="담당 역할" data-nid="role" id="role">'+roles.map(v=>'<option>'+v+'</option>').join('')+'</select><p>'+d.goal+'</p>'+serverInbox()+'<div class="work"><div><input id="search" data-nid="search" placeholder="목록 검색" value="'+esc(filter)+'"><div id="list"></div></div><div class="detail"></div></div>'+
'<div role="status" id="result"></div><div class="line foot">'+btn('back','← 이전')+d.next.map(k=>link(k,D[k].name+' ↗')).join('')+'</div></section>'+(live?'</div>':'')+'</article>'
$('#role').value=role;$('#role').onchange=e=>{role=e.target.value;msg='';list()}
$('#mode').value=mode;$('#mode').onchange=e=>{mode=e.target.value;msg='';draw()}
$('#search').oninput=e=>{filter=e.target.value;list()}
if(live){$('#feed').scrollTop=$('#feed').scrollHeight;$('#chat').oninput=e=>{S.draft=e.target.value;save()};$('#chat').onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing)act('chat')}}
list();save()}
function list(){
let count=0
$('#list').innerHTML=d.titles.map((t,j)=>{
if(mode==='빈 목록'||!t.toLowerCase().includes(filter.toLowerCase()))return ''
count++;return btn('row'+j,'<small>0'+(j+1)+'　'+esc(P.rows[j]?.state||d.info[1])+'</small><br>'+esc(t),P.i===j?'picked':'')}).join('')||'<p>검색 결과가 없습니다.</p>'
if(!count||!name().toLowerCase().includes(filter.toLowerCase())){$('.detail').innerHTML='목록에서 대상을 선택하세요.';$('#result').textContent='';return}
const r=row(),i=P.i,read=live||[101,103,104,201,202,301,401,402,403,404,408,412,424,433,436,437,441].includes(n)
$('.detail').innerHTML='<small>'+esc(r.info)+'　 /　 '+esc(r.state)+'</small><h2>'+esc(name())+'</h2>'+
(read?'<div class="copy">'+esc(n===308&&!r.released?name()+' · 22:30 예정 · 예상 '+['3.1%','4.5%','4.0%'][i]+' · 발표 대기':r.text??example())+'</div>':'<label>'+d.input+'<textarea data-nid="content" id="content">'+esc(r.edit??r.text??example())+'</textarea></label>')+
([401,402,403].includes(n)?'<label><input type="checkbox" id="auth" checked> 본인 확인 성공 모의</label>':'')+
(n===308?btn('release','발표 수신 모의')+btn('delay','일정 연기'):'')+
(n===307?'<label><input type="checkbox" id="drawAuth" checked> 추첨 권한 승인 모의</label>':'')+
(n===305?'<label><input type="checkbox" id="enable" '+(P.enabled!==false?'checked':'')+'> 입장 인사 활성화</label>':'')+
(n===310?'<label><input type="checkbox" disabled> 자동 송출 제한 · 직접 승인 필요</label>':'')+
(n===309?'<div class="copy">'+esc(r.prepared||'선택한 문구가 여기에 입력됩니다.')+'</div>':'')+
(n===312?field('interval','반복 간격 (분)',r.min||5,'number'):'')+
(n===313?'<select id="dir"><option>고점</option><option '+(r.dir==='저점'?'selected':'')+'>저점</option></select>'+field('price','기준가',r.price||[21000,6100,2600][i],'number'):'')+
(n===410?field('day','일자',r.day||new Date().toISOString().slice(0,10),'date')+field('start','시작',r.start||'14:00','time')+field('end','종료',r.end||'16:00','time'):'')+
(n===434?field('day','휴가일',r.day||new Date().toISOString().slice(0,10),'date')+field('sub','대체자',S.sub||'한결')+'잔여 '+(S.balance??12)+'일':'')+
([427,428,438,439].includes(n)?field('amount',n===438?'월 목표':n===439?'추가 예상액 (원)':'금액 (원)',r.amount||[24000,32000,45000][i],'number'):'')+
'<div class="line actions">'+ops.map((o,j)=>btn('op'+j,o.label,j===0?'primary':'')).join('')+btn('cancel','입력 취소')+'</div>'+
'<small>'+d.limit+'</small><details><summary>담당 역할과 처리 기준</summary>'+tasks.map(t=>'<p><b>'+t.roles.join(' · ')+'　'+t.title+'</b><br>'+t.job+'<br>'+t.exception+'</p>').join('')+'</details>'+
(r.history.length?'<div class="history">'+r.history.slice(0,4).map(esc).join('<br>')+'</div>':'')
ops.forEach((o,j)=>{const b=$('[data-do=op'+j+']');b.title=o.roles.join(' · ')+' — '+o.job;b.disabled=role!=='전체 역할'&&!o.roles.includes(role)})
if($('#content'))$('#content').oninput=e=>{r.edit=e.target.value;save()}
if($('#enable'))$('#enable').onchange=e=>{P.enabled=e.target.checked;save()}
$('#result').textContent=msg||r.pending||r.history[0]||'선택한 항목의 내용을 확인해 주세요.'
}

function note(m){msg=m;$('#result').textContent=m}
function send(m){chat.push(['운영팀',m,clock()]);if(chat.length>100)chat.splice(6,1)}
function jump(k){save();location.href=k+'.html'}
function act(k){
const r=row(),i=P.i, val=q=>$('#'+q)?.value.trim()
if(k==='reset'){if(confirm('이 탭의 전체 모의 업무 데이터를 초기화할까요? 검토 메모는 유지됩니다.')){sessionStorage.removeItem(key);location.reload()}return}
if(k==='back')return history.length>1?history.back():jump('index')
if(k.startsWith('row')){P.i=+k.slice(3);msg='';return draw()}
if(k==='cancel'){delete r.edit;msg='입력을 취소했습니다. 기존 처리 내역은 유지됩니다.';return draw()}
if(k==='refresh'){filter='';mode='정상';msg=r.pending?'대조 결과 미반영 · 다시 처리할 수 있습니다.':'조회 완료 · '+clock();delete r.pending;return draw()}
if(mode==='권한 없음')return note('현재 역할에 처리 권한이 없습니다.')
if(r.pending)return note(r.pending)
if(mode==='결과 미확인'){r.pending='결과 미확인 · 중복 요청이 차단됐습니다. 조회로 대조하세요.';save();return note(r.pending)}
if(mode==='충돌')return note('판본이 변경됐습니다. 다시 조회하세요.')
if(live&&S.off)return note('방송 연결 화면에서 재접속하세요.')
if(k==='release'||k==='delay'){r.released=k==='release';delete r.until;msg=r.released?'발표 수신 · 실제치 확인 가능':'일정 연기 · 예고 중지';return draw()}
if(k==='chat'){if(!val('chat'))return note('전송할 문구를 입력하세요.');send(val('chat'));S.draft='';msg='채팅에 전달했습니다.';return draw()}
const t=ops[+k.slice(2)],a=t.label,body=val('content')??r.text??example(),amount=+val('amount')
let result=t.result, state=a+' 완료',go,post,read=/조회|대조|확인|점검|열기|비교/.test(a)
if(!body)return note('내용을 입력하세요.')
if($('#amount')&&!(amount>0))return note('양수를 입력하세요.')
if($('#auth')&&!$('#auth').checked&&a!=='로그아웃')return note('본인 인증에 실패했습니다.')
if(/차단|반려|종료|취소|중지|로그아웃/.test(a)&&!confirm(name()+' · '+a+' 처리할까요?'))return note('처리를 취소했습니다.')
const previous={'역할 배정':'연결 시험','답변 송출':'승인본 조회','음성 안내':'승인본 조회','응모 마감':'이벤트 시작','이벤트 취소':'이벤트 시작','추첨':'응모 마감','당첨자 발표':'추첨','할인 송출':'선택 문구 입력','예약 해제':'반복 예약','돌파 모의':'감시 시작','감시 해제':'감시 시작','검수 완료':n===422?'계약 등록':'검수 요청','편집 완료':'편집 배정','재검수 요청':'수정본 제출','수령 확인':'발송 기록','전표 대조':'지급 기록','반납':'반출','취소 요청':'승인','취소 승인':'취소 요청','결과 기록':'이의 신청','복구 확인':'조치 저장','발행 재개':'이력 조회','해결':'전달 기록'}[a]||([409,427,434,414].includes(n)&&['승인','반려','보완 요청'].includes(a)?({409:'상신',427:'제출',434:'휴가 신청',414:'재검수 요청'})[id]:null)
if(previous&&r.last!==previous&&!(a==='감시 해제'&&r.last==='돌파 모의'))return note('먼저 ‘'+previous+'’ 단계를 확인하세요.')
if(!read&&a!=='지급 기록'&&r.last===a&&!['승인','목표 변경','의견 저장','조정'].includes(a))return note('이미 처리한 항목입니다.')
if(n===204&&S[203]?.rows[i]&&S[203].rows[i].last!=='승인')return note('승인된 판본이 없습니다.')
if(n===204&&a==='게시'&&r.published)return note('이미 게시한 판본입니다.')
if(n===204&&a==='게시'&&!S[443]?.rows[0]?.blocked)r.published=true
if(n===428&&S[427]?.rows[i]&&S[427].rows[i].last!=='승인')return note('경비 승인 전입니다.')
if(n===428&&a==='지급 기록'){
if(r.paid)return note('이미 지급했습니다. 전표만 대조하세요.')
if(S[427]?.rows[i]?.amount&&S[427].rows[i].amount!==amount)return note('승인 금액과 일치하지 않습니다.')
r.paid=true}
if(n===101)result=a==='가동'?'실행 RUN-001 · '+clock():a==='환경 점검'?body:'신규 배정 중단 · 마지막 저장 17번'
if(n===103)result=a==='누락 재개'?'18~23번 저장 완료 · 중복 0건':body
if(n===204&&a==='게시'&&S[443]?.rows[0]?.blocked)return note('발행 중지 상태입니다.')
if(n===204&&a==='실패 재개'&&!r.failed)return note('실패로 확인한 건만 재개할 수 있습니다.')
if(n===204&&a==='도착 대조'){r.failed=i===2;result=r.failed?'도착 실패 · 재개 가능':'도착 확인 · 추가 발행 차단'}
if(n===301&&a!=='권한 확인'){if(S.channel&&S.channel!==name()&&!S.off)return note('데스크에서 기존 방송을 먼저 종료하세요.');if(a==='재접속'&&S.channel&&S.channel!==name())return note('같은 채널을 선택하세요.');S.channel=name();S.off=false;go=302}
if(n===302){if(a==='방송 종료'){S.off=true;for(let x=302;x<=313;x++)delete S[x];delete S.chat;delete S.draft;delete S.hidden;return jump(301)}go=312}
if(n===303){S.hidden??={};if(a.startsWith('숨김'))S.hidden[i]=a==='숨김';if(a==='질문 인계')go=304}
if(n===304&&a==='승인본 조회'&&r.last!=='검토 요청')return note('검토를 먼저 요청하세요.')
if(n===304&&a==='음성 안내')result='음성 재생 완료 모의 · 음소거'
if(n===305&&a==='인사하기'){if(P.enabled===false)return note('인사를 활성화하세요.');if(r.greeted)return note('이미 인사한 참여자입니다.');r.greeted=true;post=body}
if(n===305&&read)result='후원 감사 처리 1건 · 추가 발송 없음'
if(n===307){if(a==='추첨'&&!$('#drawAuth').checked)return note('추첨 권한 확인 대기');if(a==='이벤트 시작'&&r.last)return note('해당 회차는 이미 시작했습니다.');result=({'이벤트 시작':'응모 3명','응모 마감':'명단 고정 · 봄비, 윤슬, 달빛','추첨':'당첨자 윤슬 · 재추첨 불가','이벤트 취소':'취소 · 발표 없음','당첨자 발표':'윤슬님 당첨을 축하드립니다!'})[a];if(a==='당첨자 발표'){post=result;S.winner=name()}}
if(n===308&&a==='실제치 송출'&&!r.released)return note('발표 전에는 실제치를 보낼 수 없습니다.')
if(n===308&&a.includes('초')){r.until=Date.now()+parseInt(a)*1000;result=name()+' · '+a+' 예고 예약';post=name()+' 발표 '+a}
if(n===309&&a==='선택 문구 입력'){r.prepared=body;result=body}
if(a.includes('송출')){if(r.sent)return note('동일 판본을 이미 전달했습니다.');post=body;r.sent=true}
if(a==='반복 예약'){if(!Number.isInteger(+val('interval'))||+val('interval')<1)return note('1분 이상의 정수를 입력하세요.');r.min=+val('interval');r.at=Date.now()+r.min*60000;result='다음 안내 '+new Date(r.at).toLocaleTimeString()}
if(a==='예약 해제')delete r.at
if(n===313){if(a==='감시 시작'){if(!(val('price')>0))return note('기준가를 입력하세요.');r.price=val('price');r.dir=val('dir');result=r.dir+' '+r.price+' 감시 중'}if(a==='돌파 모의')post=name()+' '+r.dir+' '+r.price+' 돌파'}
if(post){send(post);result='채팅 전달 · '+post}
if(n===401){S.login=a==='로그인';if(S.login)go=404}
if(n===403)go=405
if(n===404)go=[406,407,413][i]
if(n===408&&a==='원래 업무')go=407
if(n===409){if(a==='상신')r.stage=1;if(a==='승인'){if(r.stage===1){r.stage=2;state='2차 대기';result='팀장 승인 · 대표 결재 대기'}else{state='최종 승인';result='대표 결재 완료'}}}
if(n===410&&['예약','조정'].includes(a)){
let day=val('day'),start=val('start'),end=val('end')
if(!day||!start||!end||start>=end)return note('예약 시간을 확인하세요.')
if(Object.values(P.rows).some(x=>x!==r&&x.day===day&&start<x.end&&x.start<end))return note('같은 스튜디오에 기존 예약이 있습니다.')
Object.assign(r,{day,start,end});result=day+' '+start+'~'+end}
if(a==='예약 취소')delete r.day
if(n===411&&a==='자료 열기')go=408
if(n===412){S.sub=name().split(' ')[0];go=434}
if(n===415&&a==='게시 기록'&&!/^https?:\/\/\S+/.test(body))return note('게시 주소를 확인하세요.')
if(n===421){r.published=body;if(S[312]?.rows[i])delete S[312].rows[i]}
if(n===434){const days=i ? 0.5 : 1;S.balance??=12
if(a==='휴가 신청'){if(!val('day')||!val('sub')||r.used)return note('신청일, 대체자와 사용 내역을 확인하세요.');r.day=val('day');S.sub=val('sub')}
if(a==='승인'){if(S.balance<days)return note('연차가 부족합니다.');S.balance-=days;r.used=true}
if(a==='취소 승인'){S.balance+=days;r.used=false}result='잔여 연차 '+S.balance+'일'}
if(n===438){result='목표 달성률 '+Math.round(12000/amount*100)+'%';if(a==='업무 연결')go=406}
if(n===439)result='예산 잔액 '+(1200000-amount).toLocaleString()+'원'
if(n===443){if(a==='발행 중지')r.blocked=true;if(a==='발행 재개')r.blocked=false}
if(read&&result===t.result)result=n===437?Object.values([0,1,2,3,4]).map((_,x)=>['전월 10000 → 12480','19/20 · 95%','12/48 · 25%','매출 500만원 · 비용 300만원','998/1000 · 99.8%'][x])[ops.indexOf(t)]:body
if(!read||['승인본 조회','이력 조회','도착 대조','연결 시험'].includes(a)){r.last=state==='2차 대기'?'상신':a;r.state=state}
if($('#content')){r.text=body;delete r.edit}
if(amount)r.amount=amount
const pass=(k,props={})=>{
let dest=S[k]??={rows:{},i:0};dest.i=i
let item=dest.rows[i]??={history:[],info:D[k].info[0],state:D[k].info[1]}
Object.assign(item,props)}
if(n===203&&a==='승인')pass(204,{text:body,published:false})
if(n===303&&a==='질문 인계')pass(304)
if(n===307&&a==='당첨자 발표')pass(424,{info:name()+' · 윤슬'})
if(n===407)pass(408,{text:body})
if(n===410&&a==='예약')pass(411,{info:r.day+' '+r.start})
if(n===413&&a==='편집 완료')pass(414,{info:name()+' 검수 대기'})
if(n===414&&a==='승인')pass(415,{info:name()+' 승인'})
if(n===421)pass(312)
if(n===422&&a==='검수 완료')pass(309,{text:body})
if(n===424&&a==='지급 인계')pass(425,{info:name()+' · 윤슬'})
if(n===427&&a==='승인')pass(428,{amount})
msg=clock()+'　'+a+' · '+result;r.history.unshift(msg);save()
if(go)return jump(go)
draw()}
draw()
setInterval(()=>{
if($('#clock'))$('#clock').textContent=clock()
if(S.off)return
let changed=false
for(let x of Object.values(S[312]?.rows||{}))if(x.at<=Date.now()){const j=Object.values(S[312].rows).indexOf(x),p=Object.keys(S[312].rows)[j];send(S[421]?.rows[p]?.published||notices[p]);x.at=Date.now()+x.min*60000;changed=true}
if(n===308&&row().until){let left=Math.ceil((row().until-Date.now())/1000);note(left>0?'발표까지 '+left+'초':'발표 시각 · 실제치를 확인하세요.');if(left<=0){delete row().until;save()}}
if(changed){save();if(live)draw()}
},1000)
})()
