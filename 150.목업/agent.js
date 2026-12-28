(()=>{
const $=s=>document.querySelector(s),root=$('#desk'),id=+root.dataset.page,key='gl-agent-single-v3',time=(x=Date.now())=>new Date(x).toTimeString().slice(0,8),fmt=x=>x.toLocaleString('ko-KR')
const esc=x=>String(x).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('"','&quot;')
const sources=[
['네이버 카페','grindinglife 전체글보기','게시글·댓글',30,3216,24,0,0,'가동','시황 브리핑','오전 9시','오전 9시 30분'],
['WSO 게시판','트레이딩 전략','게시글·댓글',60,1840,16,6,2,'오류','전략 설명회 안내','금요일 20시','금요일 21시'],
['경제뉴스','글로벌 마켓','기사 본문',15,6234,38,0,3,'가동','미국 물가 전망','전년 대비 3.1%','전년 대비 3.2%'],
['경제지표','미국 경제 일정','발표 수치',300,102,0,0,0,'가동','고용 발표 일정','21시 30분','22시 30분'],
['제휴 메일','프로모션 수신함','제휴 문안',120,68,2,0,0,'대기','구독 할인','첫 달 10%','첫 달 20%'],
['거래 달력','미국 거래소','시장 일정',3600,12,0,0,0,'가동','장 마감 시각','16시 정상 종료','13시 조기 종료'],
['홈페이지','홈페이지 API','글·체험·가입·문의',60,214,3,0,0,'대기','서비스 공지','오전 점검','오후 점검'],
['종목 시세','관심 종목','현재가·전일 고저점',10,7102,0,0,0,'대기','AAPL','211.50 USD','213.25 USD']]
const profiles=[
['카페 글과 댓글','grindinglife · 전체글보기','게시글|글 주소|표시 댓글|저장 댓글|수집 결과',[
['시황 브리핑','/cafe/310','4','4','저장','원글 310 · 새 댓글 2건 연결 · 중복 0건'],
['장 마감 질문','/cafe/309','3','2','대조 중','댓글 1건 미수신 · 원글에 연결 대기'],
['방송 다시보기','/cafe/308','0','0','저장','새 댓글 없음 · 회원 가입 정보는 제외']]],
['게시판 상세','wsoproptrading.com · 게시판별 조회','게시판|제목|작성자|추천|댓글 확인|상세',[
['전략','전략 설명회 안내','작성자 A','14','6 / 6','저장','본문과 댓글 6건 연결 · 원문 WSO-017'],
['질문','모의 계좌 이용법','작성자 B','—','0 / 2','상세 지연','목록 수신 완료 · 상세 응답 시간 초과 · 구간 18~19'],
['공지','정기 점검','운영팀','9','1 / 1','저장','공지 본문 저장 · 댓글 작성자와 작성일 연결']]],
['기사와 키워드','등록 매체 · 기사 원문','매체|기사 제목|일치 키워드|중요도 근거',[
['경제통신','미국 물가 전망','물가 · CPI','2개 일치','물가 지표 발표 전 전망 자료 · 출처 N-318'],
['마켓뉴스','금리 결정 임박','금리','1개 일치','금리 관련 기사 · 출처 N-317'],
['글로벌경제','주간 시장 정리','—','일치 없음','원문 저장 · 중요도 분류 대기']]],
['지표 발표','경제캘린더 · 발표기관','발표 항목|예정 시각 (KST)|이전|예상|실제|상태',[
['소비자물가지수','오늘 21:30','3.0%','3.1%','—','예정','발표 전 · 실제치 미수신'],
['FOMC 기준금리','내일 03:00','4.50%','4.25%','—','예정','발표기관 공지 확인 대기'],
['비농업 고용','어제 21:30','15만','17만','18만','발표','발표기관 자료와 캘린더 시각 대조 완료']]],
['제휴 메일함','Gmail API · 전용 수신함','발신처|제목|할인 코드|행사 기간|처리',[
['차트 파트너','구독 할인','GL20','이번 달 말까지','추출 완료','메일 MSG-021 · 첫 달 20% 할인 · 행사 PROMO-21 연결'],
['교육 파트너','교육 행사 안내','EDU10','이번 주','추출 완료','메일 MSG-020 · 강의 쿠폰 10% · 행사 PROMO-20 연결'],
['제휴 운영팀','정산 안내','—','—','일반 메일','메일 MSG-019 · 할인 행사 없음']]],
['거래 일정','거래소 달력 · 현지 기준','시장|현지 기준일|거래 유형|현지 시각|한국 시각',[
['뉴욕','11월 27일','조기 종료','09:30 ~ 13:00','23:30 ~ 익일 03:00','거래소 공지에 따른 조기 종료 예시'],
['뉴욕','11월 26일','휴장','—','—','휴장일 · 정규 거래 없음'],
['서울','11월 25일','정상','09:00 ~ 15:30','09:00 ~ 15:30','거래소 현지 시간과 한국 시간 일치']]],
['홈페이지 접수','glifelabs.com · 백엔드 API','자료 유형|원본 번호|접수 항목|인계 대상|상태',[
['게시글','POST-12','서비스 공지','콘텐츠','저장','홈페이지 원글 키 확인'],
['무료체험','TRIAL-32','체험 신청','상담','저장','신청별 연락 대상 1건 생성'],
['고객 가입','MEM-24','홈페이지 회원','가입 심사','저장','고객 계정만 수집 · 직원 계정 제외'],
['고객 문의','Q-45','이용 문의','문의함','저장','홈페이지 원문과 문의 키 연결']]],
['종목 시세','시세 공급처 · 모의 피드','종목|시장|현재가|전일 고점|전일 저점|비교',[
['AAPL','NASDAQ','213.25','212.00','207.30','고점 상회','USD · 정규장 전일 기준'],
['MSFT','NASDAQ','423.00','428.00','420.00','범위 내','USD · 정규장 전일 기준'],
['005930','KRX','70,000','72,000','70,500','저점 하회','KRW · 정규장 전일 기준']]]
]
const initial=()=>({sel:0,doc:0,instance:'AG-'+crypto.getRandomValues(new Uint16Array(1))[0].toString(16).padStart(4,'0').toUpperCase(),active:false,logs:[],jobs:{}})
function create(i){
let [name,board,kind,sec,saved,dup,gap,queue,,title,old,now]=sources[i]
return {name,board,kind,sec,saved,dup,gap,queue,state:'중지',title,old,now,ref:'REF-0'+(i+1),run:5021+i,last:Date.now()-1000*[6,143,4,119,640,870,25,3][i],parts:i===1?[2,4]:[],retry:0,logs:[]}}
let S=JSON.parse(sessionStorage.getItem(key)||'null')||initial(),mode=S.mode||'정상',view='',msg='',level='',paused=false,query='',chosen=new Set(),checked='',only=false
const save=()=>{S.mode=mode;sessionStorage.setItem(key,JSON.stringify(S))}, job=()=>(S.jobs[S.sel]??=create(S.sel)),sum=k=>job()[k]
const log=(l,n,m)=>{S.logs.push([time(),l,n,m]);S.logs=S.logs.slice(-200);save()}
const B=(k,t,c='',disabled=false)=>`<button data-do="${k}" data-nid="sc${id}-${k}" class="${c}" ${disabled?'disabled':''}>${t}</button>`
const opt=(arr,a)=>arr.map(v=>`<option ${v===a?'selected':''}>${esc(v)}</option>`).join('')
const select=(k,arr,a,label)=>`<select aria-label="${label}" id="${k}" data-nid="${k}">${opt(arr,a)}</select>`
const badge=v=>`<span class="pill ${['오류','실패','누락','삭제 확인'].includes(v)?'red':['대기','보류','접근 실패','중지'].includes(v)?'amber':'green'}">●　${v}</span>`
const link=(k,t)=>`<a data-nid="to-${k}" href="${k}.html">${t} ↗</a>`
const title=(text,right='')=>`<div class="bar"><h2>${text}</h2><span class="grow"></span>${right}</div>`
const field=(k,label,x,type='text')=>`<label>${label}<input id="${k}" data-nid="${k}" type="${type}" value="${esc(x)}"></label>`
const tab=(k,t)=>B('tab-'+k,t,view===k?'on':'')
const info=(...x)=>`<dl>${x.map(([k,v])=>`<div><dt>${k}</dt><dd>${esc(v)}</dd></div>`).join('')}</dl>`
const label=['가동 현황','수집 설정','누락 대조','원문 비교']
let item=0,ready=false
const profile=()=>profiles[S.sel]
const newTab='<a href="101.html" target="_blank" rel="noopener" data-nid="new-window">＋ 새 인스턴스</a>'
function shell(){
let j=job(),p=profile()
root.innerHTML=`<header>${B('menu','☰')}<strong><i>G</i> GRIND LIFE</strong> 수집 에이전트<span class="grow"></span><span class="dev">개발 · 모의 운영</span><b>${S.instance}</b><time></time>${newTab}</header>
<div class="tabs foot">${S.active?label.map((t,i)=>`<a class="${i+101===id&&!(id===101&&location.hash==='#source')?'active':''}" href="${101+i}.html" data-nid="to-${101+i}">${t}</a>`+(i===0?`<a class="special ${id===101&&location.hash==='#source'?'active':''}" href="101.html#source" data-nid="source-tab">${p[0]}</a>`:'')).join(''):'<a href="index.html">← 전체 목업</a><b>인스턴스 시작</b>'}<span class="grow"></span>${select('mode',['정상','권한 없음','결과 미확인','충돌','DB 장애','EMQX 장애','인증 만료'],mode,'상황')}${B('refresh','↻ 조회')}</div>
<article><div class="bar heading"><h1 data-nid="sc${id}-title">${S.active?j.name+'　·　'+label[id-101]:'수집 역할 선택'}</h1>${S.active?badge(j.state):''}<span class="grow"></span>${S.active?B('exit','인스턴스 종료','',j.state==='가동'):B('reset','초기화')}</div>
<div role="status" id="result" class="${msg?'show':''}">${esc(msg)}</div>
${!S.active?launch():id===101?dashboard():`<div class="stack">${[config,reconcile,compare][id-102]()}</div>`}
<div class="bar bottom"><a href="index.html">← 전체 목업</a><span class="grow"></span>독립 실행 모의 · 한 탭에 한 역할 · 실제 외부 연결 없음</div></article>`
$('#mode').onchange=e=>{mode=e.target.value;ready=false;checked='';msg=mode==='정상'?'':mode+' 상황을 재현하고 있습니다.';shell()}
if(S.active&&id===101){
root.querySelectorAll('section[hidden] [data-do]').forEach(b=>b.remove())
$('#level').onchange=e=>{level=e.target.value;logs()}
logs();sourceRows()
$('#search').oninput=e=>{query=e.target.value;sourceRows()}
}
if(id===102&&S.active&&j.state==='가동'){
root.querySelectorAll('.form input,.form select,[data-do=op1]').forEach(b=>b.disabled=true)}
tick();save()}
function launch(){
return `<p class="intro">이 창에서 실행할 수집기 하나를 선택하세요. 다른 역할은 새 인스턴스에서 동시에 실행할 수 있습니다.</p>
<div class="startgrid"><div class="choices">${sources.map(([name,board,kind],i)=>B('row'+i,`<span>0${i+1}</span><b>${name}</b><small>${profiles[i][1]}</small><em>${kind}</em>`,S.sel===i?'pick':'')).join('')}</div>
<section class="setup"><small>INSTANCE　/　${S.instance}</small><h2>${sources[S.sel][0]}</h2><p>${profile()[1]}</p>
${info(['전용 탭',profile()[0]],['수집 범위',job().kind],['수집 주기',job().sec+'초'],['인증 참조',job().ref],['초기 범위',S.sel<2?'최근 14일':S.sel===4?'전용 메일함':'신규 수신분'],['점검 상태',ready?'인증 · MSSQL · EMQX 정상':'시험 필요'])}
<div class="bar">${B('op0','연결 시험')+B('op1','선택 역할 가동','blue',!ready)}</div>
<p>역할을 바꾸려면 이 인스턴스를 중지하고 종료하세요. 다른 창의 수집은 유지됩니다.</p></section></div>`}
function metrics(){
let j=job()
return [['실행 번호','RUN-'+j.run,'마지막 저장 '+time(j.last),''],['오늘 수신',fmt(j.saved+j.gap+j.dup),'중복 '+j.dup+'건',''],['DB 저장',fmt(j.saved),'MSSQL · 저장 확인','good'],['누락',j.gap,'실패 구간 확인 →','bad'],['통지 대기',j.queue,'EMQX 전달 대기','wait']].map(([k,v,s,c],i)=>`<a href="${i===4?'#queue':i===3?'103.html':'#source'}" data-nid="metric${i}" class="${c}"><small>${k}</small><strong>${v}</strong><small>${s}</small></a>`).join('')}
function sourceRows(){
let p=profile(),j=job()
let rows=p[3].map((row,k)=>S.sel===1&&k===1&&!j.gap?['질문','모의 계좌 이용법','작성자 B','3','2 / 2','저장','상세 복구 · 댓글 2건 확인']:row)
let shown=rows.map((r,i)=>[r,i]).filter(([r])=>r.join(' ').toLowerCase().includes(query.trim().toLowerCase()))
if(!shown.some(([,i])=>i===item))item=shown[0]?.[1]??0
$('#records').innerHTML=shown.map(([r,i])=>`<tr class="${item===i?'selected':''}" data-do="item${i}">${r.slice(0,-1).map((v,k)=>'<td>'+(k===0?B('item'+i,v,'plain'):esc(v))+'</td>').join('')}</tr>`).join('')||'<tr><td colspan="8">검색 결과가 없습니다.</td></tr>'
$('#evidence').textContent=shown.length?rows[item].at(-1):'다른 검색어를 입력하세요.'}
function dashboard(){
let j=job(),p=profile(),running=j.state==='가동'
return `<div class="metrics">${metrics()}</div>
<section id="source" ${location.hash==='#source'?'':'hidden'}>${title(p[0],`<input id="search" data-nid="search" placeholder="수집 표본 검색" value="${esc(query)}">`+B('once','즉시 수집','',!running)+B('op2','수집 중지','',!running)+B('op1','재가동','blue',running))}
<div class="bar context"><b>${esc(j.board)}</b>　${esc(j.kind)}　·　${j.sec}초 주기　·　<span id="next"></span><span class="grow"></span>${link(102,'설정')}</div>
<div class="scroll"><table><thead><tr>${p[2].split('|').map(h=>'<th>'+h+'</th>').join('')}</tr></thead><tbody id="records"></tbody></table></div>
<div class="bar"><span id="evidence"></span><span class="grow"></span>${link(104,'판본 표본')}</div></section>
${j.gap?`<div class="alert"><b>응답 시간 초과</b>　미처리 ${j.gap}건<span class="grow"></span>${link(103,'누락 구간 확인')}</div>`:''}
<section ${location.hash==='#source'?'hidden':''}>${title(j.name+' 전담 수집',B('once','즉시 수집','',!running)+B('op2','수집 중지','',!running)+B('op1','재가동','blue',running))}
${info(['대상',j.board],['수집 범위',j.kind],['실행 주기',j.sec+'초'],['마지막 저장',time(j.last)],['인증 참조',j.ref],['체크포인트','RUN-'+j.run])}
<div class="bar"><span id="schedule"></span><span class="grow"></span><a href="#source">${p[0]} 열기 →</a></div></section>
<div class="panes"><section id="queue">${title('연결 상태',B('sync','통지 재시도','',!j.queue))}
${[['계정 인증',j.ref+' · 읽기 전용','인증 만료'],['개발 DB','GL_DEV · 저장 프로시저','DB 장애'],['EMQX','통지 대기 '+j.queue+'건','EMQX 장애']].map(([a,b,c])=>`<div class="service"><div><b>${a}</b><small>${b}</small></div>${badge(mode===c?'오류':'연결')}</div>`).join('')}</section>
<section class="terminal">${title('실행 로그',select('level',['전체 로그','INFO','WARN','ERROR'],level,'로그 수준')+B('pause',paused?'재개':'일시정지')+B('download','저장'))}<div id="logs"></div></section></div>
<div class="bar bottom">${B('op0','환경 점검')+B('settings','환경설정')}<span class="grow"></span>실행 시간 <span id="uptime"></span>　·　${S.manual?'수동 갱신':'자동 갱신'}</div>
${view==='settings'?`<section id="settings">${title('에이전트 환경설정')}<div class="form">${field('timeout','응답 제한 (초)',S.timeout||15,'number')+field('retry','재시도 횟수',S.retry??3,'number')}<label>모의 수집 갱신${select('auto',['자동','수동'],S.manual?'수동':'자동','갱신 방식')}</label></div><div class="bar">${B('save','설정 저장','blue')}</div></section>`:''}
`}
function logs(){
$('#logs').innerHTML=S.logs.filter(r=>!level||level==='전체 로그'||r[1]===level).map(([t,l,n,m])=>`<div><time>${t}</time><b class="${l}">${l}</b><span>${esc(n)}　${esc(m)}</span></div>`).join('')||'로그 없음'
$('#logs').scrollTop=$('#logs').scrollHeight}
function config(){
let j=job()
return `<section>${title(j.name,badge(j.state))}<div class="sub">${tab('','수집 대상')+tab('schedule','스케줄')+tab('account','계정 및 이용 근거')}</div>
<div class="form">${view==='schedule'?field('sec','자동 실행 주기 (초)',j.sec,'number'):view==='account'?field('ref','등록 계정 참조',j.ref)+field('proof','이용 근거 위치',j.proof||'승인대장 / GL-0'+(S.sel+1)):field('board','게시판 또는 수집 범위',j.board)+field('path','출처 경로',j.path||'/source/0'+(S.sel+1))+`<label>작업 종류${select('kind',[sources[S.sel][2],'목록만'],j.kind,'작업 종류')}</label>`}</div>
${info(['인스턴스',S.instance],['계정 참조',j.ref],['이용 허가','승인일로부터 1년 · 84일 남음'],['최초 범위',S.sel<2?'최근 14일':S.sel===4?'메일 별도 범위':'신규 수신분'],['허용 항목',j.kind],['주기',j.sec+'초'])}
<p>등록된 참조만 사용합니다. 비밀번호를 입력하지 마세요. 설정 변경은 수집을 중지한 뒤 가능합니다.</p><div class="bar">${B('op0','연결 시험')+B('op1','설정 저장','blue')+B('cancel','입력 취소')}<span class="grow"></span>${link(101,'가동 현황')}</div></section>
<section>${title('연결 시험 결과')}<div id="test" class="pad">현재 입력값으로 연결 시험을 먼저 실행하세요.</div></section>`}
function reconcile(){
let j=job()
return `<section>${title(j.name+' · RUN-'+j.run,badge(j.gap?'누락':'정상'))}
${info(['수신',fmt(j.saved+j.dup+j.gap)],['DB 저장',fmt(j.saved)],['중복 제외',j.dup],['누락',j.gap],['통지 대기',j.queue],['최근 성공',time(j.last)])}
<div class="bar">${B('op0',S.sel<2?'14일 범위 확인':'수집 범위 확인')+B('op2','표본 대조')+B('sync','통지 재시도')}<span class="grow"></span>${link(104,'원문 비교')}</div></section>
<section>${title('수집 구간',B('all','누락 전체 선택'))}<div class="scroll"><table><thead><tr><th>선택</th><th>구간</th><th>결과</th><th>남은 건</th><th>근거</th></tr></thead><tbody>
<tr><td>—</td><td>기존 저장분</td><td>${badge('저장')}</td><td>0</td><td>저장 확인</td></tr>
${j.parts.map((v,i)=>`<tr><td><input type="checkbox" data-part="${i}" data-nid="part${i}" aria-label="구간 ${i+1}" ${chosen.has(i)?'checked':''} ${v?'':'disabled'}></td><td>${i?'20 ~ 23':'18 ~ 19'}</td><td>${badge(v?'누락':'복구')}</td><td>${v}</td><td>${v?'응답 시간 초과':'재수집 완료'}</td></tr>`).join('')}</tbody></table></div>
<p>저장된 자료는 건너뜁니다. 통지 대기 건은 재수집 없이 별도로 전달합니다.</p>
<div class="bar">${B('op1','누락 재개','blue',!j.gap)+B('cancel','선택 취소')}<span id="count"></span></div></section>
<section>${title('처리 이력')}<div class="pad">${S.logs.filter(x=>x[2]===j.name).slice(-5).reverse().map(x=>esc(x.join('　'))).join('<br>')||'추가 처리 없음'}</div></section>`}
function compare(){
let j=job(),i=S.doc
return `<section>${title(j.name+' · 원문 기록','읽기 전용')}<div class="sub">${['수정','삭제 확인','접근 실패'].map((x,k)=>B('doc'+k,x,i===k?'on':'')).join('')}</div>
${info(['원문키','SRC-'+S.sel+'0'+(i+1)],['관찰키','OBS-'+j.run+'-'+i],['실행','RUN-'+j.run],['원문',j.title],['관계',S.sel<2?(i?'원글의 댓글':'게시물 본문'):job().kind],['상태',['내용 수정','삭제 확인','판정 보류'][i]])}</section>
<section>${title('판본 대조',B('op0',only?'전체 보기':'차이 보기')+B('cancel','선택 초기화'))}
<div class="versions">${[0,1].map(k=>`<div><small>${k&&i===2?'관찰 실패':(k+1)+'판'}　·　${time(j.last-(1-k)*3600000)}</small><h3>${j.title}</h3>${only?'':'<p>'+(i?'연결된 자료':'공지에서 확인한 내용')+'</p>'}<mark>${i===0?(k?j.now:j.old):k?(i===1?'출처에서 삭제한 항목입니다.':'접근 권한 확인 실패'):'변경된 내용을 확인했습니다.'}</mark></div>`).join('')}</div>
<p>${['원문키 일치 · 변경된 문구를 강조했습니다.','출처가 삭제를 명시했습니다. 이전 판본과 삭제 근거를 보관합니다.','접근 실패만으로 삭제를 확정할 수 없습니다. 기존 판본을 유지합니다.'][i]}</p><div class="bar">${link(103,'수집 구간 복귀')}</div></section>`}
function tick(){
$('header time').textContent=time()
if(!S.active||id!==101)return
let j=job()
$('#uptime').textContent=new Date(Date.now()-S.start).toISOString().slice(11,19)
$('#schedule').textContent=$('#next').textContent=j.state==='중지'?'중지됨':S.manual?'수동 실행':mode!=='정상'||S.pending?'자동 실행 보류':'다음 실행 '+Math.max(0,Math.ceil((j.last+1000*j.sec-Date.now())/1000))+'초 후'}
function notify(m){msg=m;$('#result').textContent=m;$('#result').classList.add('show')}
function collect(j){
const count=1+j.run%5
j.run++;j.last=Date.now();j.saved+=count
if(mode==='EMQX 장애')j.queue+=count
log('INFO',j.name,'RUN-'+j.run+' · '+count+'건 저장'+(mode==='EMQX 장애'?' · 통지 대기':''))}
function form(){return Object.fromEntries([...root.querySelectorAll('.form input,.form select')].map(e=>[e.id,e.value.trim()]))}
root.onchange=e=>{if(e.target.hasAttribute('data-part')){
let x=+e.target.dataset.part;e.target.checked?chosen.add(x):chosen.delete(x);$('#count').textContent=chosen.size+'개 구간 선택'}}
root.oninput=e=>{if(e.target.closest('.form')&&id===102){checked='';$('#test').textContent='입력 변경 · 다시 시험하세요.'}}
root.onclick=e=>{
let el=e.target.closest('[data-do]');if(!el)return
let k=el.dataset.do,j=job()
if(k==='menu')return document.body.classList.toggle('toggle')
if(k==='reset'){if(confirm('이 탭의 수집 에이전트 모의 데이터만 초기화할까요?')){sessionStorage.removeItem(key);location.reload()}return}
if(k==='pause'){paused=!paused;el.textContent=paused?'재개':'일시정지';if(!paused)logs();return}
if(k==='download'){let a=document.createElement('a');a.href=URL.createObjectURL(new Blob([S.logs.map(row=>row.join('  ')).join('\n')],{type:'text/plain;charset=utf-8'}));a.download='agent.log';a.click();setTimeout(()=>URL.revokeObjectURL(a.href),1000);return}

if(k.startsWith('item')){item=+k.slice(4);sourceRows();return}
if(k==='exit'&&j.state==='중지'){
S.mode=mode='정상';S.pending=false;
log('INFO',j.name,'인스턴스 종료');j.logs=S.logs;S.logs=[];S.active=false;S.doc=0;save();location.replace('101.html');return}
if(k.startsWith('row')||k.startsWith('tab-')||k.startsWith('doc')||['cancel','refresh','settings'].includes(k)){
msg='';checked='';chosen.clear()
if(k.startsWith('row')){if(S.active)return;S.sel=+k.slice(3);S.doc=0;ready=false}
if(k.startsWith('tab-'))view=k.slice(4)
if(k.startsWith('doc'))S.doc=+k.slice(3)
if(k==='cancel'){only=false;query='';S.doc=0;view='';msg='선택과 미저장 입력을 초기화했습니다.'}
if(k==='refresh'){ready=false;mode='정상';query='';msg=S.pending?'대조 완료 · 미반영 확인, 재시도 가능':'조회 완료 · '+time();S.pending=false}
if(k==='settings')view=view?'':'settings'
shell();if(k==='settings'&&view)$('#settings').scrollIntoView();return}
if(k==='op2'&&id===101&&S.active&&mode!=='권한 없음'){
if(!confirm(j.name+' 수집만 중지할까요?'))return
j.state='중지';msg=j.name+' 중지 · 마지막 저장 RUN-'+j.run;log('WARN',j.name,msg);return shell()}
if(mode==='권한 없음')return notify('현재 역할에 처리 권한이 없습니다.')
if(S.pending||mode==='결과 미확인'){S.pending=true;save();return notify('결과 미확인 · 중복 요청 차단 · 조회로 대조하세요.')}
if(mode==='충돌')return notify('다른 작업자가 설정을 변경했습니다. 다시 조회하세요.')
if(mode==='빈 목록')return notify('처리할 대상이 없습니다.')
if(mode==='인증 만료'||mode==='DB 장애'){if(S.active)log('ERROR',j.name,mode+' · 저장 보류');msg=mode+' · 저장과 가동을 보류했습니다.';return shell()}

if(!S.active){
if(mode!=='정상')return notify('시작 조건 미충족 · '+mode)
if(k==='op0'){ready=true;msg=j.name+' · 대상 및 인증 확인 · MSSQL 저장 프로시저 접근 정상 · EMQX 연결 정상';return shell()}
if(k==='op1'&&ready){S.active=true;ready=false;S.start=Date.now();j.first??=S.start;S.logs=j.logs;j.state='가동'
log('INFO',j.name,'역할 고정 · '+S.instance+' · '+j.kind)
if(j.gap)log('WARN',j.name,'이전 누락 '+j.gap+'건 별도 복구 필요')
collect(j);msg=j.name+' 전담 수집을 시작했습니다.';return shell()}
return}
if(k==='sync'){
if(mode==='EMQX 장애')return notify('EMQX 연결 실패 · 대기 건을 보존했습니다.')
msg='통지 '+j.queue+'건 전달 완료 · 저장 건수 유지';j.queue=0;log('INFO',j.name,msg);return shell()}
if(id===101){
if(k==='save'){
let f=form()
if(!Number.isInteger(+f.timeout)||+f.timeout<1||!Number.isInteger(+f.retry)||f.retry===''||+f.retry<0||+f.retry>10)return notify('제한 시간은 1초 이상, 재시도는 0~10회로 입력하세요.')
S.timeout=+f.timeout;S.retry=+f.retry;S.manual=f.auto==='수동';view='';msg='환경설정을 저장했습니다.'}
if(k==='op0')msg='개발 PC 01 · 인증 정상 · GL_DEV 저장 '+fmt(sum('saved'))+'건 · EMQX '+(mode==='EMQX 장애'?'장애':'연결')+' · 미통지 '+sum('queue')+'건 · 누락 '+sum('gap')+'건'
if(k==='once'){collect(j);msg=j.name+' · 즉시 수집 완료 · 기존 누락 별도 관리'}


if(k==='op1'){if(mode!=='정상')return notify('연결 상태를 확인하세요.')
j.state='가동';msg=j.name+' 재가동 · RUN-'+j.run+' 이후부터 수집';collect(j)}
if(k==='op0'||k==='save')log('INFO',S.instance,msg)}
if(id===102){
let f=form(),sig=JSON.stringify(f)
if(Object.values(f).some(v=>!v)||('sec' in f&&(!Number.isInteger(+f.sec)||+f.sec<5||+f.sec>86400)))return notify('빈 항목을 채우고 주기는 5~86400초 사이 정수로 입력하세요.')
if(f.ref&&!/^REF-0[1-8]$/.test(f.ref))return notify('등록된 참조 REF-01 ~ REF-08만 사용할 수 있습니다.')
if(f.path&&!/^\/[\w가-힣/-]+$/.test(f.path))return notify('개발 출처의 상대 경로만 입력하세요.')
if(k==='op0'){checked=sig;$('#test').textContent=time()+' · 인증 정상 · 읽기 허용';return notify('연결 시험 성공 · 아직 설정은 저장되지 않았습니다.')}
if(checked!==sig)return notify('변경한 입력값으로 연결 시험을 먼저 실행하세요.')
if(f.sec)f.sec=+f.sec
Object.assign(j,f);checked='';msg=j.name+' · 설정 저장 완료';log('INFO',j.name,msg)}
if(id===103){
if(k==='all'){chosen=new Set(j.parts.map((v,i)=>v?i:-1).filter(x=>x>=0));shell();$('#count').textContent=chosen.size+'개 구간 선택';return}
if(k==='op0')msg=S.sel<2?'최초 14일 · '+new Date(j.first-13*86400000).toLocaleDateString()+' ~ '+new Date(j.first).toLocaleDateString():S.sel===4?'제휴 메일은 게시판 최초 14일 수집에서 제외합니다.':'수신 시점부터 신규 자료만 수집합니다.'
if(k==='op2')msg='RUN-'+j.run+' · '+j.title+' · 표본 1건 저장 확인 · 통지 대기 '+j.queue+'건'
if(k==='op1'){
if(j.state!=='가동')return notify('재수집은 가동 후 가능합니다.')
if(!chosen.size)return notify('재개할 누락 구간을 선택하세요.')
let count=0;chosen.forEach(i=>{count+=j.parts[i];j.parts[i]=0});chosen.clear()
j.gap-=count;j.saved+=count;j.last=Date.now();if(mode==='EMQX 장애')j.queue+=count

msg='재수집 '+count+'건 저장 · 남은 누락 '+j.gap+'건 · 중복 저장 0건';log('INFO',j.name,msg)}}
if(id===104){only=!only;msg=only?'변경된 문구만 표시합니다.':'전체 판본을 표시합니다.'}
shell()}
shell()

window.addEventListener('hashchange',()=>{if(S.active){shell();window.scrollTo(0,0)}})
window.addEventListener('pageshow',e=>{if(e.persisted)location.reload()})
setInterval(()=>{
tick()
if(!S.active||S.manual||mode!=='정상'||S.pending)return
let j=job()
if(j.state==='가동'&&Date.now()-j.last>=j.sec*1000){
collect(j)
if(id===101){$('.metrics').innerHTML=metrics();if(!paused)logs();tick()}
}
},1000)
})()
