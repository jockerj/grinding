(()=>{
const $=s=>document.querySelector(s),root=$('#desk'),id=+root.dataset.page,n=id===408?407:id,dbkey='gl-office-v1'
const roles=['개발자','인플루언서','편집자','CRM 담당자','관리자','재무 담당자','인사 담당자'],staff=['시온','지안','한결','하늘','민서','서진','지유','다온','윤슬','은우']
const home=[[441,440,442,443,406],[410,411,414,421,413],[413,414,415,410,406],[419,416,417,425,422],[409,405,427,434,438],[428,429,430,439,427],[432,434,433,435,405]]
const group=[['내 업무',[404,406,407,409,410,411,412]],['콘텐츠 제작',[413,414,415]],['고객 관리',[416,419,417,418]],['방송 운영',[420,421,422,423,424,425,426]],['경비 · 자산',[427,428,429,430,431]],['인사 · 계정',[434,432,433,435,405]],['경영 성과',[436,437,438,439]],['시스템 관리',[440,441,442,443,444,445]]]
const initial=()=>({role:4,stage:4,records:{},balances:{},issued:100,audit:[],files:{}})
const S=JSON.parse(sessionStorage.getItem(dbkey)||'null')||initial(),save=()=>sessionStorage.setItem(dbkey,JSON.stringify(S)),role=()=>S.role,user=()=>staff[role()]
const day=(offset=0)=>{let t=new Date();t.setDate(t.getDate()+offset);return [t.getFullYear(),String(t.getMonth()+1).padStart(2,'0'),String(t.getDate()).padStart(2,'0')].join('-')}
const now=()=>day()+' '+new Date().toTimeString().slice(0,5),esc=v=>String(v??'').replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('"','&quot;')
const name=k=>screens[k].name,fmt=x=>Number(x).toLocaleString('ko-KR'),num=x=>Number(x)||0
const extra={408:[0,1,2,3,4,5,6],444:[0,4],445:[0,4]}
const allowed=(f,r=role())=>f[3]<=S.stage&&(r<5?f[4][r]==='O':f[4]==='OOOOO'||(r===5?[115,116,117,118,119,122,136,137,143,144,145]:[69,70,73,74,123,124,125,126,127,128,129,130,146]).includes(f[0]))
const can=(k,r=role())=>k===404||extra[k]?.includes(r)||features.some(f=>f[1]===k&&allowed(f,r))
const firstRole=k=>[4,0,1,2,3,5,6].find(r=>can(k,r))
const schema=schemas[n],states=k=>[...new Set(schemas[k].flow.flatMap(([from,,to])=>[...from.split('+'),to]))]
const steps={405:['승인 대기','재직','재직','재직','퇴사'],410:['확정','대기','확정'],413:['검수 중','수정 요청','편집 중','기획'],414:['검수 중','수정 요청','검수 중','승인'],419:['미답변','미배정','검토 중','승인','전달','해결'],427:['심사 대기','작성 중','승인','보완'],434:['승인 대기','작성 중','승인','취소 대기','승인 대기'],441:['실패','가동','가동','가동','가동','가동']}
const dueLabel=k=>({410:'일정일',415:'게시일',416:'다음 연락일',422:'만료일',427:'지출일',430:'갱신일',434:'휴가 시작일',442:'인증 만료일',438:'기준월',433:'근무일',437:'기준일',436:'기준일'})[k]||'처리 기한'
function records(k){
if(!S.records[k]){
const m=schemas[k],seq=steps[k]||states(k)
S.records[k]=m.rows.map((v,i)=>{
const state=seq[i%seq.length],owner=({413:v[2],414:i%2?'다온':'한결',419:i%2?'은우':'하늘',441:'시온',410:v[6],434:v[0],432:'지유',428:'서진',405:'민서'})[k]||staff[(i+1)%7]
let row={key:k+'-'+String(i+1).padStart(3,'0'),v:v.slice(),state,owner,due:day((k===434?3:i===0?-1:i-1)+ (k===434?i:0)),note:({407:['신규 직원은 계정 승인 후 팀 캘린더를 확인하세요.','방송 30분 전 음향과 송출 상태를 확인합니다.','금요일까지 다음 주 편집 일정을 확정합니다.','답변 전 문의 채널과 고객 번호를 확인하세요.','장비 반출 전에 보유자를 지정하세요.'][i],419:'고객이 '+v[0]+'에 대한 안내를 요청했습니다.',414:'해당 시점의 자막과 음량을 확인해 주세요.',405:'직원 초대 및 계정 상태 확인',440:'영향 범위 확인 후 복구 결과를 기록하세요.'})[k]||'',history:[[day(-3)+' 09:20',owner,'등록 · '+state,'']]}
if(k===427&&i===5)row.owner='시온'
if(k===434&&['승인','취소 대기'].includes(state))S.balances[v[0]]=12-num(v[2])
if(k===405&&state==='재직')row.history.unshift([day()+' 08:45',v[0],'로그인 성공','사내 웹'],[day(-2)+' 13:10','민서','권한 변경',v[1]+' · '+v[2]])
if(k===421&&state==='확인')row.history.unshift([day()+' 11:00','지안','송출 확인',v[1]])
return row})
}
return S.records[k]}
const pending=r=>!['완료','해결','종료','취소','확인','반려','철회','취소 완료','승인','게시 완료','재직','퇴사','가동','유료 전환','수령 완료','전표 확인','정산 완료','복구','공개','집계'].includes(r.state)
const deadline=r=>{let k=+r.key.slice(0,3);return [427,434,433,437,436,438,415].includes(k)?'':r.due}
const overdue=r=>pending(r)&&!!deadline(r)&&deadline(r)<day()
const scorecards={
405:['승인 대기','재직','퇴사'],409:['1차 대기','대표 대기','승인'],410:['대기','확정','완료'],413:['편집 중','검수 중','수정 요청'],414:['검수 중','수정 요청','승인'],416:['신청','상담 중','유료 전환'],427:['심사 대기','보완'],428:['지급 대기','지급 완료'],431:['보관','반출 중','점검 중'],434:['승인 대기','취소 대기'],440:['접수','조치 중','복구'],441:['가동','실패','중지'],443:['발행 중','중지','대조 완료']}
const portfolio=[
[[441,'실패','수집 실패'],[440,'조치 중','복구 진행'],[442,'사용 중','연동 서비스']],
[[410,'확정','확정 일정'],[414,'검수 중','승인 요청'],[423,'승인 대기','송출 검토']],
[[413,'편집 중','편집 중'],[414,'수정 요청','수정 요청'],[415,'게시 대기','게시 대기']],
[[419,'미답변','미답변'],[419,'기한 초과','기한 초과 문의'],[416,'신청','신규 체험']],
[[405,'승인 대기','계정 승인'],[427,'심사 대기','경비 심사'],[409,'대표 대기','최종 결재']],
[[428,'지급 대기','지급 대기'],[429,'검토 중','정산 검토'],[430,'사용 중','구독 계약']],
[[434,'승인 대기','휴가 승인'],[434,'취소 대기','취소 검토'],[432,'인계 중','인사 인계']]]
function highlights(){return '<div class="highlights">'+portfolio[role()].filter(([k])=>can(k)).map(([k,s,t])=>'<a href="'+k+'.html?state='+encodeURIComponent(s)+'">'+t+'　<b>'+records(k).filter(r=>s==='기한 초과'?overdue(r):r.state===s).length+'건</b>　↗</a>').join('')+'</div>'}
const B=(k,t,c='',disabled=false)=>`<button data-nid="sc${id}-${k}" data-action="${k}" class="${c}" ${disabled?'disabled':''}>${esc(t)}</button>`
const link=(k,t=name(k),key='',c='')=>`<a class="${c}" data-nid="to-${k}-${key}" href="${k}.html${key?'?item='+encodeURIComponent(key):''}">${esc(t)}</a>`
const sel=(k,values,v,label,opts=values)=>`<select id="${k}" data-nid="${k}" aria-label="${label}">${values.map((x,i)=>`<option value="${esc(x)}" ${String(v)===String(x)?'selected':''}>${esc(opts[i])}</option>`).join('')}</select>`
const field=(key,t,v,type='text')=>`<label>${t}<input data-nid="${key}" id="${key}" type="${type}" value="${esc(v)}" step="any"></label>`
const pill=s=>`<span class="tag ${/실패|미답변|반려|보완|초과|중지|긴급/.test(s)?'danger':/대기|요청|접수|작성|미배정|검토/.test(s)?'warn':/완료|승인|해결|확정|가동|재직|저장/.test(s)?'ok':''}">${esc(s)}</span>`
let q='',stageFilter='',filter='',owner='',sort='기본순',page=0,focus='',calendar=false,offset=0,detail=null,origin=null,toast='',month=0
const param=new URLSearchParams(location.search),rowKey=param.get('item'),feature=+param.get('f')
let chosenFeature=features.find(f=>f[0]===feature&&f[1]===n)
if(chosenFeature&&chosenFeature[3]>S.stage)S.stage=chosenFeature[3]
if(chosenFeature&&!allowed(chosenFeature)){S.role=roles.findIndex((_,r)=>allowed(chosenFeature,r));toast='해당 업무를 담당하는 '+roles[role()]+' 직무로 열었습니다.'}
if(!can(n)&&!param.has('keep')){let r=firstRole(n);if(r!==undefined){S.role=r;toast='이 화면을 검토할 수 있는 '+roles[r]+' 직무로 열었습니다.'}}
if(param.has('state'))filter=param.get('state')
if([102].includes(feature))filter='미답변'
if([74].includes(feature))focus='history'
if(feature===87||feature===83)calendar=true
const accessible=()=>features.filter(f=>allowed(f))
function shortcuts(){return `<aside>
${group.map(([title,keys])=>{let ks=keys.filter(k=>can(k));return ks.length?'<section><h4>'+title+'</h4>'+ks.map(k=>link(k,k===404?'직무별 홈':name(k),'',k===n?'active':'')).join('')+'</section>':''}).join('')}
<section><h4>계정</h4>${link(401,'로그인 · 로그아웃')}${link(402,'직원 초대 · 복구')}${can(403)?link(403):''}</section></aside>`}
function shell(){
root.innerHTML=`<div class="workspace"><header>${B('nav','☰')}<strong>인트라넷</strong>${link(404,'직무별 홈')}${B('shortcuts','내 업무 메뉴')}<span class="grow"></span>${B('directory','업무 찾기 · 88')}${sel('stage',[1,2,3,4],S.stage,'도입 범위',['1단계','1~2단계','1~3단계','전체 단계'])}<span class="avatar">${user()[0]}</span>${sel('role',roles.map((_,i)=>i),role(),'직무 전환',roles)}${B('reset','초기화')}</header>
<article><div class="line subhead"><small>${day()}　 /　 ${roles[role()]} · ${user()}　 /　 SC-${id}</small><span class="grow"></span><small>검토용 예시 데이터</small></div>
<div class="line"><h1 data-nid="sc${id}-title">${id===404?roles[role()]+' 업무 홈':name(id)}</h1><span class="grow"></span><div id="actions" class="line"></div></div>
<div id="result" role="status">${esc(toast)}</div><div id="content"></div></article></div>
<dialog id="dialog"></dialog>`
$('#role').onchange=e=>{S.role=+e.target.value;save();location.href=(id>=405&&can(n)?id:404)+'.html?keep'}
$('#stage').onchange=e=>{S.stage=+e.target.value;save();location.href=(can(n)?id:404)+'.html?keep'}
if(!can(n))$('#content').innerHTML='<div class="box pad">이 업무는 현재 직무 또는 도입 단계에 포함되지 않습니다. 상단에서 범위를 변경하세요.</div>'
else if(id<=403)auth()
else if(id===404)dashboard()
else list()
save()}
function auth(){
const login=id===401
$('#content').innerHTML=`<section class="box auth"><small>GRIND LIFE　/　직원 계정</small><h2>${login?'업무 시작':id===402?'초대와 복구':'관리자 확인'}</h2>
${login?sel('account',roles.map((_,i)=>i),role(),'체험 계정',roles.map((r,i)=>staff[i]+' · '+r)):field('reference',id===402?'초대 또는 복구 번호':'인증 요청 번호',id===402?'INV-001':'MFA-002')}
<p><label><input type="checkbox" id="proof" checked> 본인 인증 성공 모의</label></p>
<div class="line">${login?B('login','로그인','primary')+B('logout','로그아웃'):id===402?B('invite','초대 수락','primary')+B('recover','비밀번호 재설정'):B('verify','추가 인증','primary')}</div><p>${login?link(402,'직원 초대 수락 및 계정 복구'):link(401,'로그인으로 돌아가기')}</p><small>실제 비밀번호는 입력하지 마세요.</small></section>`}
function dashboard(){
let keys=[...new Set([...home[role()],406,407,410,427,434])].filter(k=>can(k))
let tasks=keys.flatMap(k=>records(k).filter(r=>pending(r)&&(![427,434].includes(k)||[4,5,6].includes(role())||r.owner===user())).map(r=>({k,r})))
const rows=tasks.filter(({r})=>!filter||filter==='기한 초과'&&overdue(r)||filter==='내 담당'&&r.owner===user()||filter==='오늘'&&deadline(r)===day())
$('#actions').innerHTML=link(406,'업무 요청하기 →','','primary')
$('#content').innerHTML=`<div class="stats">${[['처리 대기',tasks.length],['오늘',tasks.filter(t=>deadline(t.r)===day()).length],['기한 초과',tasks.filter(t=>overdue(t.r)).length],['내 담당',tasks.filter(t=>t.r.owner===user()).length]].map(([t,v],i)=>B('home'+i,t+'　'+v,i===2?'late':'')).join('')}</div>
${highlights()}<div class="homegrid"><section class="box">${section(filter||'검토할 업무',rows.length+'건')}<div class="scroll"><table><thead><tr><th>업무</th><th>담당자</th><th>기한</th><th>상태</th></tr></thead><tbody>${rows.map(({k,r})=>`<tr><td>${link(k,r.v[0],r.key)}<small>${name(k)}</small></td><td>${r.owner}</td><td class="${overdue(r)?'late':''}">${deadline(r).slice(5)||"—"}</td><td>${pill(r.state)}</td></tr>`).join('')}</tbody></table></div>${rows.length?'':'<p>해당 업무가 없습니다.</p>'}</section>
<div><section class="box">${section('자주 쓰는 업무')}${keys.slice(0,6).map(k=>link(k,name(k)+'　↗','','shortcut')).join('')}</section>
<section class="box">${section('사내 공지')}${records(407).filter(r=>r.state!=='초안').slice(0,3).map(r=>link(408,r.v[0],r.key,'shortcut')).join('')}</section></div></div>`}
function section(t,sub=''){return '<div class="line pad"><h2>'+esc(t)+'</h2><span class="grow"></span><small>'+esc(sub)+'</small></div>'}
function directory(){
openDialog(`${dlgHead('업무 찾기 · 개발일정 88건')}<div class="line pad"><input id="find" placeholder="업무명 또는 요구번호 검색">${sel('when',['전체 단계',1,2,3,4],'','단계별 찾기')}<label><input type="checkbox" id="mine"> 현재 직무만</label></div><div id="matches"></div>`)
let update=()=>{$('#matches').innerHTML=features.filter(f=>(!$('#mine').checked||allowed(f))&&($('#when').value==='전체 단계'||+$('#when').value===f[3])&&('R-'+String(f[0]).padStart(3,'0')+f[2]+name(f[1])).toLowerCase().includes($('#find').value.toLowerCase())).map(f=>`<a class="shortcut" href="${f[1]}.html?f=${f[0]}"><small>R-${String(f[0]).padStart(3,'0')} · ${f[3]}단계 · ${f[5]}</small>${f[2]}　→　${name(f[1])}</a>`).join('')||'<p>일치하는 업무가 없습니다.</p>'}
$('#when').onchange=$('#mine').onchange=$('#find').oninput=update;update()}
const numeric=['금액','일수','점수','평점','기준가','매출','환불','입금','월 비용','예산','집행','예상 매출','사용량','한도','월 목표','실적','누락 수','응모 수','원본 건수','복원 건수','전주','금주','이전 실적','현재 실적']
const calc={429:['미입금',v=>fmt(v[1]-v[2]-v[3])+'원'],436:['증감',v=>fmt(v[2]-v[1])+v[3]],437:['증감',v=>fmt(v[2]-v[1])+v[3]],438:['달성률',v=>percent(v[3],v[2])],439:['잔여 예산',v=>fmt(v[2]-v[3])+'원'],442:['사용률',v=>percent(v[1],v[2])],445:['차이',v=>fmt(v[2]-v[3])+'건'],434:['연차 잔여',v=>(S.balances[v[0]]??12)+'일']}
const percent=(v,t)=>+t?(v/t*100).toFixed(1)+'%':'—'
const scoped=r=>{if([4,6].includes(role()))return true
if(n===427)return role()===5||r.owner===user()
if([434,435,433].includes(n))return r.v[0]===user()
return true}
const visible=()=>records(n).filter(scoped).filter((r,i)=>n!==437||allowed(features[[132,132,133,133,134,134,135,136,136,137,138][i]-67]||features[0]))
const canNew=()=>![408,412,424,425,428,436,437,441,445].includes(id)
const numberFields=()=>schema.fields.map((x,i)=>numeric.includes(x)?i:-1).filter(i=>i>=0)
function filtered(){
let a=visible().filter(r=>[r.key,...r.v,r.note,r.owner].join(' ').toLowerCase().includes(q.trim().toLowerCase())&&(!owner||owner===r.owner)&&(!filter||(filter==='기한 초과'?overdue(r):filter==='미처리'?pending(r):filter===r.state)))
if(sort==='기한순')a.sort((x,y)=>x.due.localeCompare(y.due))
if(sort==='최근 변경순')a.sort((x,y)=>y.history[0][0].localeCompare(x.history[0][0]))
return a}
function list(){
const all=visible(),unique=a=>[...new Set(a)]
$('#actions').innerHTML=(n===410?B('calendar',calendar?'목록 보기':'달력 보기'):'')+(n===405?B('audit','접속·변경 이력'):'')+B('csv','CSV 저장')+(canNew()?B('new',({405:'＋ 직원 초대',406:'＋ 업무 요청',409:'＋ 기안',410:'＋ 일정 등록',427:'＋ 경비 작성',434:'＋ 휴가 작성',419:'＋ 문의 접수',440:'＋ 장애 접수'})[n]||'＋ 신규 등록','primary'):'')
let summary=[['전체',all.length],['미처리',all.filter(pending).length],['기한 초과',all.filter(overdue).length]]
if(n===419)summary.push(['미답변',all.filter(r=>r.state==='미답변').length])
else if(n===427||n===428)summary.push(['합계',fmt(all.reduce((s,r)=>s+num(r.v[2]),0))+'원'])
else if(n===434)summary.push(['내 잔여 연차',(S.balances[user()]??12)+'일'])
else if(n===438)summary.push(['목표 미달',all.filter(r=>+r.v[3]<+r.v[2]).length])
else summary.push(['처리됨',all.filter(r=>!pending(r)).length])
if(scorecards[n])summary=[summary[0],...scorecards[n].map(s=>[s,all.filter(r=>r.state===s).length]),...scorecards[n].length===2?[summary[3]]:[]]
if([436,437,438,439].includes(n)){
let total=i=>all.reduce((z,r)=>z+num(r.v[i]),0)
summary=n===439?[['항목',all.length],['예산',fmt(total(2))],['집행',fmt(total(3))],['잔여',fmt(total(2)-total(3))]]:n===438?[['목표',all.length],['달성',all.filter(r=>+r.v[3]>=+r.v[2]).length],['미달',all.filter(r=>+r.v[3]<+r.v[2]).length],['조치 중',all.filter(r=>r.state==='조치 중').length]]:[['지표',all.length],['증가',all.filter(r=>+r.v[2]>+r.v[1]).length],['감소',all.filter(r=>+r.v[2]<+r.v[1]).length],['동일',all.filter(r=>+r.v[2]===+r.v[1]).length]]}
$('#content').innerHTML=`<div class="chips">${features.filter(f=>f[1]===n&&allowed(f)).map(f=>`<a class="${feature===f[0]?'picked':''}" href="${n}.html?f=${f[0]}">${f[2]} · ${f[3]}단계</a>`).join('')}</div>
<div class="stats">${summary.map(([t,v],i)=>([436,437,438,439].includes(n)||i===3&&n!==419&&scorecards[n]?.length!==3)?'<div>'+t+'　'+v+'</div>':B('filter'+i,t+'　'+v,/기한 초과|실패|보완/.test(t)?'late':'')).join('')}</div>
<section class="box"><div class="line pad"><input id="query" data-nid="search" placeholder="번호 · 제목 · 내용 검색" value="${esc(q)}">${sel('filter',['','미처리','기한 초과',...states(n)],filter,'상태',['전체 상태','미처리','기한 초과',...states(n)])}${sel('owner',['',...unique(all.map(r=>r.owner))],owner,'담당자',['전체 담당자',...unique(all.map(r=>r.owner))])}${sel('sort',['기본순','기한순','최근 변경순'],sort,'정렬')}${B('clear','조건 초기화')}<span class="grow"></span><small id="total"></small></div><div id="table"></div></section>`
$('#query').oninput=e=>{q=e.target.value;page=0;table()}
$('#filter').onchange=$('#owner').onchange=$('#sort').onchange=()=>{filter=$('#filter').value;owner=$('#owner').value;sort=$('#sort').value;page=0;table()}
table()}
function table(){
let a=filtered(),pages=Math.max(1,Math.ceil(a.length/8))
page=Math.min(page,pages-1)
$('#total').textContent='조회 '+a.length+'건'
if(calendar)return monthGrid(a)
let cols=schema.fields.slice(0,4),computed=calc[n]
$('#table').innerHTML=`<div class="scroll"><table><thead><tr><th>번호</th>${cols.map(x=>'<th>'+x+'</th>').join('')}${computed?'<th>'+computed[0]+'</th>':''}<th>담당자</th><th>${dueLabel(n)}</th><th>상태</th><th>처리</th></tr></thead><tbody>${a.slice(page*8,page*8+8).map(r=>`<tr data-action="open:${r.key}"><td><small>${r.key}</small></td>${r.v.slice(0,4).map((v,i)=>`<td title="${esc(v)}">${i===0?'<b>'+esc(v)+'</b>':numeric.includes(cols[i])?fmt(v):esc(v)}</td>`).join('')}${computed?'<td><b>'+computed[1](r.v)+'</b></td>':''}<td>${esc(r.owner)}</td><td class="${overdue(r)?'late':''}">${r.due}</td><td>${pill(r.state)}</td><td>${B('open:'+r.key,'상세 →','flat')}</td></tr>`).join('')}</tbody></table></div>${a.length?'':'<p>조회 결과가 없습니다. 검색 조건을 변경하세요.</p>'}
<div class="line pager">${B('prev','‹','',!page)} ${page+1} / ${pages} ${B('next','›','',page+1>=pages)}</div>`}
function monthGrid(a){
let d=new Date();d.setDate(1);d.setMonth(d.getMonth()+offset);let yy=d.getFullYear(),mm=d.getMonth()+1
let html='<div class="line pad">'+B('lastmonth','‹')+yy+'년 '+mm+'월'+B('nextmonth','›')+'</div><div class="month">'+'일월화수목금토'.split('').map(x=>'<b>'+x+'</b>').join('')+'<div></div>'.repeat(d.getDay())
for(let i=1;i<=new Date(yy,mm,0).getDate();i++){
let date=[yy,String(mm).padStart(2,'0'),String(i).padStart(2,'0')].join('-')
html+='<div>'+i+a.filter(r=>r.due===date).map(r=>B('open:'+r.key,r.v[4]+' '+r.v[0])).join('')+records(434).filter(r=>r.state==='승인'&&r.due===date).map(r=>'<small>'+esc(r.v[0])+' 휴가</small>').join('')+'</div>'}
$('#table').innerHTML=html+'</div>'}
function openDialog(html){let d=$('#dialog');d.innerHTML=html;if(!d.open)d.showModal();d.scrollTop=0}
function dlgHead(t){return '<div class="line pad head"><h2>'+esc(t)+'</h2><span class="grow"></span>'+B('close','닫기')+'</div>'}
function history(r){
return '<div class="history">'+r.history.map(([t,u,a,v])=>'<div><small>'+esc(t)+'　'+esc(u)+'</small><b>'+esc(a)+'</b> '+esc(v)+'</div>').join('')+'</div>'}
function actions(r){
return schema.flow.filter(([from,a])=>from.split('+').includes(r.state)&&permitted(a))}
function permitted(a){
if(['1차 승인','최종 승인','취소 승인','권한 변경','접근 차단','품질 평가'].includes(a))return [4,6].includes(role())
if(n===427&&['승인','보완 요청'].includes(a))return [4,5].includes(role())
if(n===434&&['승인','반려'].includes(a))return [4,6].includes(role())
if(n===414)return a==='수정본 제출'?role()===2:role()===1
if(n===440&&a!=='댓글')return role()===0
if(n===410&&a==='외부 동기화')return role()===0&&S.stage>=4
if(n===428&&a==='세무 자료 연계'||n===433&&a==='급여 도구 연계')return S.stage>=4
if(n===435&&a!=='이의 신청')return [4,6].includes(role())
return true}
function show(key){
origin=records(n).find(r=>r.key===key)
detail=origin?structuredClone(origin):{v:schema.fields.map(()=>''),owner:user(),state:schema.flow[0][0].split('+')[0],due:day(),note:'',history:[]}
let r=detail
if(!origin&&n===434){r.v=[user(),'연차','1',S.sub||'한결']}
if(!origin&&n===410){r.v[4]='10:00';r.v[5]='11:00'}
let readOnly=id===408||[412,436,437,441,424].includes(n)||n===427&&['승인','심사 대기'].includes(r.state)||n===434&&r.state!=='작성 중'||n===428&&['전표 확인','연계 완료'].includes(r.state)
let related=({407:408,410:411,411:407,416:419,417:416,419:418,420:426,430:427,432:405,440:441,436:437})[n]
let html=dlgHead((origin?r.key+'　':'신규　')+name(id))+`<div class="line pad">${pill(r.state)} <small>${roles[role()]} · ${user()}</small><span class="grow"></span>${related&&can(related)?link(related,name(related)+' ↗',related===408?r.key:''):''}</div>
<div class="fields">${schema.fields.map((f,i)=>field('v'+i,f,r.v[i],numeric.includes(f)?'number':['시작','종료'].includes(f)?'time':'text')).join('')}<label>담당자${sel('assignee',staff,r.owner,'담당자')}</label>${field('due',dueLabel(n),r.due,'date')}</div>
${n===427?'<label class="block">증빙 파일 선택 · 파일명만 보관<input type="file" accept="image/*,.pdf" id="receipt"></label>':''}
${calc[n]&&origin?'<p><b>'+calc[n][0]+'　'+calc[n][1](r.v)+'</b></p>':''}
${n===439&&origin?'<p>예상 매출　보수적 '+fmt(r.v[4]*.9)+'원　기준 '+fmt(r.v[4])+'원　낙관적 '+fmt(r.v[4]*1.1)+'원</p>':''}
<label class="block">상세 내용<textarea id="note" data-nid="content">${esc(r.note)}</textarea></label>
<label class="block">처리 의견 · 인계 내용<textarea id="reason" data-nid="reason" placeholder="반려·보완 요청 시 사유를 입력하세요."></textarea></label>
<div class="line pad">${origin?B('comment','댓글 추가'):''}${origin&&r.target?link(r.target[0],'후속 업무 열기 →',r.target[1]):''}</div>
${origin?section('처리 이력',r.history.length+'건')+history(r):''}
<div class="footer"><div id="err"></div><div class="line">${B('close','취소')}<span class="grow"></span>${!readOnly?B('save',origin?'수정 저장':'등록','primary'):''}${origin&&id!==408?actions(r).map(([,a],i)=>B('act:'+a,a,i?'':'primary')).join(''):''}</div></div>`
openDialog(html)
if(readOnly)$('#dialog').querySelectorAll('.fields input,.fields select,#note,#receipt').forEach(e=>e.disabled=true)
if(n===428)$('#v2').disabled=true
if(n===427&&![4,5].includes(role()))$('#assignee').disabled=true
if($('#receipt'))$('#receipt').onchange=e=>{if(e.target.files[0])$('#v3').value=e.target.files[0].name}
if(n===434&&![4,6].includes(role()))$('#v0').disabled=true
if(n===434&&origin&&r.state==='승인 대기'&&![4,6].includes(role()))$('#err').textContent='관리자 또는 인사 담당자가 승인할 수 있습니다.'
if(n===427&&r.state==='심사 대기'&&role()!==4)$('#err').textContent='관리자 직무에서 승인 또는 보완 요청을 처리합니다.'}
function audit(){
openDialog(dlgHead('접속 및 권한 변경 이력')+history({history:records(405).flatMap(r=>r.history.map(([t,u,a,v])=>[t,u,r.v[0]+' · '+a,v])).concat(S.audit).sort((a,b)=>b[0].localeCompare(a[0]))}))}
function error(m){$('#err').textContent=m}
function sendTo(k,v,owner,r,state){
let rows=records(k),target=rows.find(x=>x.source?.[1]===r.key)
if(!target){target={key:k+'-'+(++S.issued),history:[],source:[n,r.key]};rows.unshift(target)}
Object.assign(target,{v,owner,due:r.due,state:state||schemas[k].flow[0][0],note:r.note})
target.history.unshift([now(),user(),'인계 접수',r.key]);r.target=[k,target.key]}
function persist(action){
let r=detail,why=$('#reason').value.trim(),entry=action==='댓글',before=r.state
if(!entry){
r.v=schema.fields.map((_,i)=>$('#v'+i).value.trim());r.owner=$('#assignee').value;r.due=$('#due').value;r.note=$('#note').value.trim()
if(r.v.some(x=>!x)||!r.due)return error('입력하지 않은 항목을 확인하세요.')
if(numberFields().some(i=>!Number.isFinite(+r.v[i])||+r.v[i]<0))return error('숫자 항목은 0 이상으로 입력하세요.')
if(['반려','수정 요청','가입 반려','보완 요청','이의 신청','접근 차단','인계','이관','취소 요청','후속 업무 등록'].includes(action)&&!why)return error('처리 의견을 입력하세요.')
if(['이관','인계'].includes(action)&&origin&&origin.owner===r.owner)return error('새 담당자를 선택하세요.')
if(n===410&&action!=='예약 취소'){
if(r.v[4]>=r.v[5])return error('종료 시각은 시작 이후로 지정하세요.')
if(records(n).some(x=>x.key!==r.key&&x.state==='확정'&&x.due===r.due&&x.v[3]===r.v[3]&&x.v[4]<r.v[5]&&x.v[5]>r.v[4]))return error('같은 장소에 겹치는 예약이 있습니다.')}
if(n===417&&action==='회원 승인'&&r.v[3]!=='확인')return error('본인 확인 결과가 필요합니다.')
if(n===415&&!/^https?:\/\//.test(r.v[2]))return error('게시 URL을 확인하세요.')
if(n===427&&+r.v[2]<=0)return error('지출 금액은 0보다 커야 합니다.')
if(n===434){
const [who,,days,sub]=r.v,left=S.balances[who]??12
if(who===sub||+days<=0||+days%0.5!==0)return error('대체자와 휴가 일수(0.5일 단위)를 확인하세요.')
if(action==='승인'){if(+days>left)return error('연차 잔여 일수가 부족합니다.');S.balances[who]=left-days}
if(action==='취소 승인')S.balances[who]=left+Number(days)}
if(action!=='저장'){
const t=actions(r).find(([,a])=>a===action);if(!t)return error('현재 상태에서 처리할 수 없습니다.')
r.state=t[2]}
if(n===413&&action==='편집 배정')r.owner=r.v[2]
if(n===427&&action==='승인')sendTo(428,[r.v[0],r.owner,r.v[2],'입력 대기','입력 대기'],'서진',r)
if(n===428&&((action==='지급 기록'&&r.v[3]==='입력 대기')||(action==='전표 대조'&&r.v[4]==='입력 대기')))return error('처리 근거 번호를 입력하세요.')
if(n===413&&action.includes('검수 요청'))sendTo(414,[r.v[0],'v1','00:00','썸네일 준비',r.v[3]],'지안',r)
if(n===414&&['승인','수정 요청','수정본 제출'].includes(action)){
let video=records(413).find(x=>r.source?x.key===r.source[1]:x.v[0]===r.v[0])
if(video){video.state=r.state;video.history.unshift([now(),user(),action,why])}
if(action==='승인')sendTo(415,[r.v[0],video?.v[1]||'마켓','','00:00','00:30'],video?.v[2]||'한결',r)}
if(n===424&&action==='지급 인계')sendTo(425,[r.v[0],r.v[2],r.v[3],'입력 대기'],'하늘',r)
if(n===425&&action==='발송 기록'&&r.v[3]==='입력 대기')return error('발송 증빙을 입력하세요.')
if(n===438&&action==='후속 업무 등록'||n===415&&action==='쇼츠 의뢰')sendTo(406,[r.v[0]+' · '+action,'높음',n===438?'경영':'제작',n===438?'목표 개선':'편집'],r.owner,r)
if(n===441&&action==='재실행'){r.v[2]=new Date().toTimeString().slice(0,8);r.v[3]='0'}
if(n===412&&action==='대체자 선택')S.sub=r.v[0]
if(n===431&&action==='반납'){r.v[2]='장비실';r.v[3]='보관함'}
if(n===431&&action==='반출')r.v[2]=r.owner
}else{if(!why)return error('댓글 내용을 입력하세요.');r=structuredClone(origin)}
if(!origin){r.key=n+'-'+(++S.issued);records(n).unshift(r)}
r.history.unshift([now(),user(),action==='저장'?(origin?'수정':'신규 등록'):action,why+(before!==r.state?'　'+before+' → '+r.state:'')])
if(origin)Object.assign(origin,r)
save();$('#dialog').close();toast=r.key+' · '+(action==='저장'?'저장 완료':action+' 처리 완료')+'　'+r.state
if(!origin){filter='';owner='';q='';page=0}
list();$('#result').textContent=toast
if(r.target)$('#result').insertAdjacentHTML('beforeend','　'+link(r.target[0],name(r.target[0])+' 열기 →',r.target[1]))
if(n===412&&action==='대체자 선택')location.href='434.html?new=1'
if(entry)show(r.key)}
function csv(){
let rows=[['번호',...schema.fields,'담당자',dueLabel(n),'상태'],...filtered().map(r=>[r.key,...r.v,r.owner,r.due,r.state])]
let txt=rows.map(row=>row.map(x=>'"'+String(x).replace(/^[=+@-]/,"'$&").replaceAll('"','""')+'"').join(',')).join('\r\n')
let a=document.createElement('a');a.href=URL.createObjectURL(new Blob(['\uFEFF'+txt],{type:'text/csv;charset=utf-8'}));a.download=name(n)+'.csv';a.click();setTimeout(()=>URL.revokeObjectURL(a.href),1000)}
root.onclick=e=>{
let el=e.target.closest('[data-action]');if(!el||el.disabled)return
let [k,v]=el.dataset.action.split(':')
if(k==='nav')return document.body.classList.toggle('toggle')
if(k==='shortcuts')return openDialog(dlgHead(roles[role()]+' 업무 메뉴')+shortcuts())
if(k==='reset'){if(confirm('현재 탭의 인트라넷 모의 데이터를 초기화할까요?')){sessionStorage.removeItem(dbkey);location.href='404.html'}return}
if(k==='close')return $('#dialog').close()
if(k==='directory')return directory()
if(k==='audit')return audit()
if(k==='csv')return csv()
if(k==='new'||k==='open')return show(v)
if(k==='save'||k==='act'||k==='comment')return persist(k==='save'?'저장':k==='comment'?'댓글':v)
if(k.startsWith('home')){filter=['','오늘','기한 초과','내 담당'][+k.at(-1)];return dashboard()}
if(id<=403){
if(k==='logout'){S.login=false;save();$('#result').textContent='로그아웃했습니다.';return}
if(!$('#proof').checked||$('#reference')&&!$('#reference').value.trim()){$('#result').textContent='인증 정보를 확인하세요.';return}
if(k==='login'){S.role=+$('#account').value;S.login=true;S.audit.unshift([now(),user(),'로그인 성공',roles[role()]]);save();location.href='404.html';return}
if(k==='verify'){location.href='405.html';return}
$('#result').textContent=k==='invite'?'초대를 수락했습니다. 관리자 승인 대기 중입니다.':'인증 수단 재설정을 모의했습니다.';return}
if(k.startsWith('filter')){let t=(scorecards[n]?['',...scorecards[n]]:['','미처리','기한 초과','미답변'])[+k.at(-1)];filter=t===filter?'':t;page=0}
if(k==='clear'){q=filter=owner='';sort='기본순';page=0}
if(k==='calendar')calendar=!calendar
if(k==='nextmonth')offset++
if(k==='lastmonth')offset--
if(k==='prev')page--
if(k==='next')page++
list()}
shell()
if(can(n)&&schema){
if(rowKey&&visible().some(r=>r.key===rowKey))show(rowKey)
else if(focus==='history')audit()
else if(param.has('new')&&canNew())show()
else if(id===408)show(records(407)[0].key)}
})()
