(()=>{
'use strict'
const $=s=>document.querySelector(s),root=$('#desk'),id=+root.dataset.page,key='gl-supervisor-v1'
if(location.search==='?review')return
const time=(t=Date.now())=>new Date(t).toTimeString().slice(0,8),stamp=t=>new Date(t).toLocaleDateString('sv-SE')+' '+time(t)
const fmt=x=>Number(x).toLocaleString('ko-KR'),esc=x=>String(x??'').replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;')
const base=[
['네이버 카페','전체글보기',1250],['WSO 게시판','거래 전략',328],['제휴 메일','제휴 수신함',12,'인증 실패'],['경제뉴스','경제통신',3520],['경제지표','발표기관',15,'만료 임박'],['종목 시세','나스닥 100',52310],['홈페이지','문의·체험',0,'미구동'],['거래 달력','미국 시장',38,'응답 중단'],['경제뉴스','글로벌 마켓',105,'수집 정체'],['종목 시세','국내 주식',1320,'API 만료']]
const templates=[
['긴급뉴스 발생','경제뉴스','AI','긴급','news/breaking','챗봇'],
['전일 저점 이탈','종목 시세','하향 돌파','전일 저점','market/low','챗봇'],
['전일 고점 돌파','종목 시세','상향 돌파','전일 고점','market/high','챗봇'],
['경제지표 발표','경제지표','키워드','실제치','calendar/result','챗봇'],
['제휴 행사','제휴 메일','키워드','할인','partner/deal','인트라넷'],
['장애 감지','에이전트','상태','장애','ops/fault','개발자'],
['무료체험 신청','홈페이지','키워드','체험','crm/trial','인트라넷'],
['발표 1분 전','경제지표','시간','60','calendar/soon','챗봇']]
const srcs=[...new Set([...base.map(x=>x[0]),'에이전트'])]
const sources=[
[3,'거래소 전산 장애로 선물 거래 일시 중단','거래소가 전산 장애로 선물 거래를 중단했다고 공지했습니다. 재개 시각은 미정입니다.','긴급'],
[5,'나스닥 100 전일 저점 이탈','전일 저점 21,500 · 직전 21,502 → 현재 21,498','',21502,21498,21500,21800],
[3,'주간 증시 전망','증권사가 다음 주 시장 전망 보고서를 발표했습니다.','일반'],
[3,'거래소 장애 관련 후속 보도','앞서 발표한 거래 중단 사유에 관한 후속 설명입니다.','중복'],
[4,'고용지표 발표','비농업 고용 실제치 18만 · 예상 17만'],
[2,'차트 도구 구독 행사','이번 달 구독료 20% 할인 · GL20'],
[5,'나스닥 100 저점 아래 유지','직전 21,498 → 현재 21,492','',21498,21492,21500,21800],
[5,'나스닥 100 고점 돌파','직전 21,798 → 현재 21,803','',21798,21803,21500,21800],
[4,'FOMC 발표 예정','기준금리 발표 1분 전','',0,0,0,0,60],
[0,'카페 신규 게시물','원글 310 · 댓글 두 건'],
[6,'체험 신청 접수','홈페이지 무료체험 신청 T-102'],
[3,'중앙은행 긴급 회의 소집','중앙은행이 긴급 회의를 소집하고 입장문을 예고했습니다.','긴급'],
[8,'해외 거래소 긴급 휴장','거래소가 시스템 장애로 당일 거래를 종료한다고 공식 발표했습니다.','긴급'],
[8,'글로벌 주간 시장 보고서','지난주 주요 지수의 등락을 요약한 보고서입니다.','일반']]
const tabs={201:['종합관제','에이전트 목록','인증 관리','처리량'],202:['수집 데이터 및 판단 이력','프롬프트 · 모델 관리','AI 사용량 · 비용'],203:['이벤트 정의','발생 이력','전체 판정','정의 변경 이력'],204:['메시지 전달','토픽 관리','연결 상태'],205:['장애 · 복구','실행 로그','점검 · 알림 설정','기존 검토 업무']}
const initial=()=>({agents:base.map(([role,target,count,s='정상'],i)=>({code:'AG-'+String(i+1).padStart(2,'0'),role,target,count,state:s,host:'WIN-0'+(i%2+1),beat:s==='미구동'?null:s==='응답 중단'?900:3+i,success:s==='미구동'?null:['인증 실패','수집 정체','API 만료'].includes(s)?2100:s==='응답 중단'?930:12+i,days:s==='API 만료'?-1:s==='만료 임박'?3:65+i,expected:true})),
rules:templates.map(([name,src,type,cond,topic,to],i)=>({code:'EVT-'+String(i+1).padStart(3,'0'),name,src,type,cond,topic:'grind/event/'+topic,to,ver:1,on:true,min:30})),
data:[],decisions:[],events:[],messages:[],logs:[],changes:[],faults:[],online:true,model:'뉴스 분류 모델 A',prompt:'시장에 즉시 영향을 주는 공식 발표나 거래 중단만 긴급으로 분류하세요. 후속 보도와 전망 기사는 제외하세요.',pv:1,limit:30,stale:300,days:7,recipient:'개발 담당자',interval:30,versions:[],auto:false})
let S=JSON.parse(sessionStorage.getItem(key)||'null'),tab=0,q='',filter='',msg='',start=0
const save=()=>sessionStorage.setItem(key,JSON.stringify(S)),log=(level,text,t=Date.now())=>S.logs.unshift({level,text,t}),agent=k=>S.agents.find(a=>a.code===k)
function sample(i,t=Date.now()){
let [a,title,body,grade='',prev,price,low,high,seconds]=sources[i]
return {key:'RAW-'+(1001+S.data.length),agent:S.agents[a].code,src:S.agents[a].role,title,body,grade,prev,price,low,high,seconds,t}}
function decide(r,x){
let pass=false,reason='',grade='',ai=r.type==='AI'
if(ai){
grade=x.grade||'미판정'
pass=grade===r.cond
reason=({'거래소 전산 장애로 선물 거래 일시 중단':'거래소가 선물 거래 중단을 공식 발표했고 재개 시각이 미정이어서 즉시 거래에 영향을 줍니다.','중앙은행 긴급 회의 소집':'중앙은행이 예정에 없던 회의와 입장문 발표를 예고해 시장 변동 가능성이 큽니다.','해외 거래소 긴급 휴장':'거래소가 시스템 장애로 당일 거래 종료를 확정해 남은 주문과 거래 일정에 영향을 줍니다.','글로벌 주간 시장 보고서':'지난주 지수를 요약한 자료로 새로 발표된 시장 조치가 없습니다.','주간 증시 전망':'증권사의 전망이며 정책 변경이나 거래 조치가 확정된 내용은 없습니다.','거래소 장애 관련 후속 보도':'앞서 수집한 거래 중단 관련 후속 설명이며 재개 시각 등 새로 확인된 사실이 없습니다.'})[x.title]||({긴급:'공식 기관의 긴급 조치이며 시장에 즉각적인 영향이 예상됨',일반:'전망 자료이며 확정된 시장 조치가 없음',중복:'같은 사건의 후속 보도로 신규 사실이 없음'})[grade]||'모의 응답 없음'
}
else if(r.type.includes('돌파')){
let down=r.type==='하향 돌파',line=down?x.low:x.high
pass=down?x.prev>=line&&x.price<line:x.prev<=line&&x.price>line
reason=line==null?'시세 표본 필요':'직전 '+fmt(x.prev)+' → 현재 '+fmt(x.price)+' · '+r.cond+' '+fmt(line)+(pass?' 경계 통과':' 경계 통과 없음')}
else if(r.type==='시간'){pass=x.seconds===Number(r.cond);reason='발표까지 '+(x.seconds??'미정')+'초 · 설정 '+r.cond+'초'}
else {pass=(x.title+' '+x.body).includes(r.cond);reason='조건 “'+r.cond+'” '+(pass?'일치':'불일치')}
return {pass,reason,grade,ai}}
function deliver(e,fail=false){
const r=e.rule,state=!S.online||fail?'발행 실패':'수신 대기'
let m={key:'MSG-'+(S.messages.length+1),ev:e.key,topic:r.topic,to:r.to,title:e.title,body:e.body,t:e.t,state,tries:1,trail:[]}
m.trail.push([e.t,state]);S.messages.unshift(m);log(state==='발행 실패'?'ERROR':'INFO',m.key+' · '+m.topic+' · '+state,e.t)}
function judge(r,x,fail=false){
const v=decide(r,x),dup=S.events.some(e=>e.rule.code===r.code&&(e.raw===x.key||e.title===x.title&&x.t-e.t<r.min*60000))
const outcome=!r.on?'비활성':!v.pass?'조건 불일치':dup?'중복 억제':'발생'
const d={...v,key:'DEC-'+(S.decisions.length+1),raw:x.key,title:x.title,t:x.t,rule:{...r},outcome,model:S.model,prompt:S.prompt,pv:S.pv,tokens:326,cost:0.0024}
S.decisions.unshift(d);log('INFO',d.key+' · '+r.name+' · '+outcome,x.t)
if(outcome==='발생'){
let e={key:'EV-'+(S.events.length+1),dec:d.key,raw:x.key,rule:d.rule,title:x.title,body:x.body,t:x.t}
S.events.unshift(e);deliver(e,fail)}
return d}
function ingest(x,fail=false){
S.data.unshift(x);log('INFO',x.key+' · '+x.agent+' · '+x.title,x.t)
return S.rules.filter(r=>r.src===x.src&&r.on).map(r=>judge(r,x,fail))}
function alertAgent(a,t=Date.now()){
const text=a.code+' '+a.role+' · '+a.state
S.faults.unshift({agent:a.code,text,t,state:'미조치'})
ingest({key:'RAW-'+(1001+S.data.length),agent:a.code,src:'에이전트',title:text,body:'장애 · '+a.target+' · '+S.recipient,t})}
if(!S){
S=initial()
S.agents.filter(a=>a.state!=='정상').forEach((a,i)=>alertAgent(a,Date.now()-(60-i)*60000))
ingest(sample(13,Date.now()-48*60000))
ingest(sample(12,Date.now()-42*60000))
;[9,10,5,4,2,0,3,6,1].forEach((i,j)=>ingest(sample(i,Date.now()-(12-j)*60000),i===5))
S.messages.slice(1).forEach(m=>{if(m.state==='수신 대기'){m.state='수신 확인';m.trail.push([m.t+1000,m.state])}})
save()}
if(!S.rawCases){
const examples=[['판단 실패','AI 응답 시간 초과'],['판단 대기','분류 작업 배정 대기'],['판단 중','모델 응답 대기']]
examples.forEach(([aiState,issue],i)=>{
const row=sample([2,11,0][i],Date.now()-(1200-i*60)*1000)
S.data.unshift({...row,aiState,issue,title:'[모의 '+(i+1)+'] '+row.title})})
S.rawCases=true;save()}
const btn=(k,t,c='',disabled=false)=>`<button data-cmd="${k}" class="${c}" data-nid="sv-${id}-${k}" ${disabled?'disabled':''}>${esc(t)}</button>`
const link=(k,s,t)=>`<a href="${k}.html#${s}">${esc(t)}</a>`
const field=(k,t,v,type='text')=>`<label>${t}<input type="${type}" id="${k}" data-nid="${k}" value="${esc(v)}"></label>`
const sel=(k,t,values,v,labels=values)=>`<label>${t}<select id="${k}" data-nid="${k}">${values.map((a,i)=>`<option value="${esc(a)}" ${a===v?'selected':''}>${esc(labels[i])}</option>`).join('')}</select></label>`
const pill=t=>`<span class="pill ${/실패|오류|중단|미구동|만료$|정체|미조치/.test(t)?'bad':/대기|주의|임박|중지|중복|불일치|비활성/.test(t)?'warn':'ok'}">${esc(t)}</span>`
const info=rows=>'<dl>'+rows.map(([t,v])=>'<div><dt>'+t+'</dt><dd>'+esc(v??'—')+'</dd></div>').join('')+'</dl>'
const bar=(t,b='')=>'<div class="line pad"><h2>'+esc(t)+'</h2><span></span>'+b+'</div>'
const card=(t,x,b='')=>'<section>'+bar(t,b)+x+'</section>'
const table=(heads,rows,dated=false)=>'<div class="scroll"><table><thead><tr>'+heads.split('|').map(t=>'<th>'+t+'</th>').join('')+'</tr></thead><tbody>'+rows.map(([k,...cells])=>'<tr '+(k?'data-cmd="'+k+'"':'')+'>'+cells.map((v,i)=>'<td>'+(i===0&&k?btn(k,v,'plain')+(dated?'<small>'+stamp(found(S.decisions,v).t)+'</small>':''):v)+'</td>').join('')+'</tr>').join('')+'</tbody></table></div>'+(rows.length?'':'<p>해당하는 기록이 없습니다.</p>')
const query=(rows,fn=x=>x.state)=>rows.filter(x=>(!filter||fn(x)===filter)&&JSON.stringify(x).toLowerCase().includes(q.toLowerCase()))
const agelist=a=>table('ID|역할 · 대상|상태|신호|최근 성공|오늘 저장|장비',a.map(x=>['a:'+x.code,x.code,esc(x.role)+'<small>'+esc(x.target)+'</small>',pill(x.state),age(x.beat),age(x.success),fmt(x.count),esc(x.host)]))
const healthyAgent=a=>['정상','만료 임박'].includes(a.state)
for(const a of S.agents)if(a.beat!=null&&a.lastSignal==null)a.lastSignal=Date.now()-a.beat*1000
function overview(){
const current=agent(S.selectedAgent)||agent('AG-03')||S.agents[0]
const rawIds=new Set(S.data.filter(o=>o.agent===current.code).map(o=>o.key))
const events=S.events.filter(e=>rawIds.has(e.raw))
const faults=S.faults.filter(f=>f.agent===current.code)
const planned=S.agents.filter(a=>a.expected),normal=planned.filter(healthyAgent)
const summary=metrics([['가동 예정',planned.length,'go:201:1'],['정상',normal.length,'health:ok'],['비정상',planned.length-normal.length,'health:bad'],['미구동',planned.filter(a=>a.state==='미구동').length,'go:201:1:미구동'],['오늘 수집',fmt(S.agents.reduce((s,a)=>s+a.count,0)),'go:201:3'],['발생 이벤트',S.events.length,'go:203:1']])
const rows=S.agents.map(a=>{
const active=a===current,ok=healthyAgent(a)
const health=!a.expected?pill('점검 제외'):ok?pill('정상'):'<span class="pill bad">비정상</span>'
return '<tr data-cmd="select:'+a.code+'" aria-selected="'+active+'"><td>'+btn('select:'+a.code,a.code,'plain')+'</td><td>'+esc(a.role)+'</td><td>'+esc(a.target)+'</td><td>'+health+'</td><td>'+esc(a.state==='정상'?'가동 중':a.state==='만료 임박'?'API 만료 임박':a.state)+'</td><td class="quantity">'+fmt(a.count)+'</td><td>'+(a.lastSignal?stamp(a.lastSignal):'수신 기록 없음')+'</td><td>'+btn('a:'+a.code,'상세','plain')+'</td></tr>'
}).join('')
const grid='<div class="scroll"><table class="fleet"><thead><tr><th>ID</th><th>수집 역할</th><th>수집 대상</th><th>정상 여부</th><th>상태</th><th class="quantity">금일 수집 (건)</th><th>최근 확인 시간</th><th>관리</th></tr></thead><tbody>'+rows+'</tbody></table></div>'
const eventList=events.map(e=>btn('e:'+e.key,time(e.t)+'　'+e.title,'feed')).join('')||'<p>발생한 이벤트가 없습니다.</p>'
const faultList=faults.map(f=>btn('a:'+current.code,time(f.t)+'　'+f.text+' · '+f.state,'feed'+(f.state==='복구'?'':' warning'))).join('')||'<p>장애 및 경고 기록이 없습니다.</p>'
return '<div class="overview">'+summary+card('에이전트 가동 현황',grid,'<small>행 선택 시 아래 두 목록이 함께 바뀝니다.</small>'+link(201,1,'전체 관리 →'))+
'<div class="focusline" aria-live="polite"><b>'+current.code+'　'+esc(current.role)+'</b>　'+esc(current.target)+'</div><div class="agentPanels">'+
card('실시간 이벤트 · '+events.length+'건',eventList)+card('장애 및 경고 · '+faults.length+'건',faultList)+'</div></div>'+card('실시간 서버 로그',logs(S.logs.slice(0,6)),link(205,1,'전체 로그 →'))}
const age=s=>s==null?'없음':s<60?s+'초 전':Math.floor(s/60)+'분 전'
const metrics=arr=>'<div class="metrics">'+arr.map(([t,v,k])=>`<button data-cmd="${k}" data-nid="metric-${k}">${t}<strong>${v}</strong></button>`).join('')+'</div>'
const logs=rows=>'<div class="logs">'+rows.map(x=>`<div>${time(x.t)}　<b class="${x.level}">${x.level}</b>　${esc(x.text)}</div>`).join('')+'</div>'
const uniq=a=>[...new Set(a)]

function trace(d){
const o=found(S.data,d.raw),e=S.events.find(e=>e.dec===d.key),m=e&&S.messages.find(m=>m.ev===e.key)
const state=m?.state||(e?'기록 없음':'미발행')
const published=m?.trail.find(([,status])=>status==='수신 대기'||status==='수신 확인')
const why=d.outcome==='중복 억제'?'동일 사건이 '+d.rule.min+'분 이내에 이미 발생했습니다.':d.outcome==='조건 불일치'?'판정 결과 '+d.grade+' · 발행 기준 '+d.rule.cond+' 불일치':d.outcome
return {o,e,m,state,published,why}}
let picked='',pane=0,rawFilters={}
const statusLabels=['대상 아님','판단 대기','판단 중','판단 완료','판단 실패','재판단']
const rawSelect=(id,title,items,labels=items)=>sel(id,title,['',...items],rawFilters[id]||'',['전체',...labels])
function aiFilters(){
const codes=uniq([...S.agents.map(a=>a.code),...S.data.map(o=>o.agent)])
return '<div class="line filters rawFilters">'+
field('since','수집 시작일',rawFilters.since||'','date')+field('until','종료일',rawFilters.until||'','date')+
rawSelect('aiAgent','수집 에이전트',codes,codes.map(k=>k+' · '+(agent(k)?.role||'')+' / '+(agent(k)?.target||'')))+
rawSelect('sourceType','데이터 종류',uniq(S.data.map(o=>o.src)))+
rawSelect('statusAI','AI 판단 상태',statusLabels)+
rawSelect('aiGrade','AI 판정 결과',uniq(['긴급','일반','중복',...S.decisions.filter(d=>d.ai).map(d=>d.grade)]))+
rawSelect('eventFilter','이벤트',['발생','미발생','중복 억제','조건 불일치'])+
rawSelect('aiDelivery','메시지 전달',['수신 확인','수신 대기','발행 실패','미발행'])+
'<label class="rawQuery">통합 검색<input id="search" data-nid="search" placeholder="제목 · 원문 · 판단 사유 · 토픽" value="'+esc(q)+'"></label>'+btn('clear','조회 초기화')+'</div>'}
function bundle(o){
const ds=S.decisions.filter(d=>d.raw===o.key),ai=ds.filter(d=>d.ai)
const events=S.events.filter(e=>e.raw===o.key),messages=S.messages.filter(m=>events.some(e=>e.key===m.ev))
const state=o.aiState||(ai.some(d=>d.recheck)?'재판단':ai.length?'판단 완료':'대상 아님')
return {o,ds,ai,events,messages,state}}
function matches({o,ds,ai,events,messages,state}){
const f=rawFilters,date=stamp(o.t).slice(0,10)
if(f.since&&date<f.since||f.until&&date>f.until||f.aiAgent&&o.agent!==f.aiAgent||f.sourceType&&o.src!==f.sourceType||f.statusAI&&state!==f.statusAI)return false
if(f.aiGrade&&!ai.some(d=>d.grade===f.aiGrade))return false
if(f.eventFilter==='발생'&&!events.length||f.eventFilter==='미발생'&&events.length)return false
if(['중복 억제','조건 불일치'].includes(f.eventFilter)&&!ds.some(d=>d.outcome===f.eventFilter))return false
if(f.aiDelivery&&(f.aiDelivery==='미발행'?messages.length>0:!messages.some(m=>m.state===f.aiDelivery)))return false
return [o.key,o.title,o.body,o.agent,o.src,agent(o.agent)?.target,...ds.flatMap(d=>[d.key,d.reason,d.rule.name,d.grade]),...events.map(e=>e.key),...messages.flatMap(m=>[m.key,m.topic,m.to,m.body])].join(' ').toLowerCase().includes(q.trim().toLowerCase())}
function rawList(){
const rows=S.data.map(bundle).filter(matches).sort((a,b)=>b.o.t-a.o.t)
const current=rows.find(r=>r.o.key===picked)||rows.slice(0,4).find(r=>r.ai.length&&r.messages.length)||rows[0]
picked=current?.o.key||''
const headline=bar('수집 데이터　'+rows.length+' / '+S.data.length+'건','<small>원문 1건당 한 행 · 행을 선택하면 아래에 상세 이력이 표시됩니다.</small>')
if(!current)return '<section>'+headline+'<p>'+(rawFilters.since>rawFilters.until&&rawFilters.until?'시작일과 종료일을 확인하세요.':'조회 조건에 맞는 원문이 없습니다.')+'</p></section>'
const body=rows.map(({o,ds,ai,events,messages,state})=>{
let grades=uniq(ai.map(d=>d.grade)).join(' · ')
return '<tr data-cmd="raw:'+o.key+'" aria-selected="'+(picked===o.key)+'"><td>'+btn('raw:'+o.key,time(o.t),'plain')+'<small>'+stamp(o.t).slice(0,10)+'</small></td><td>'+o.agent+'<small>'+esc(o.src)+'</small></td><td><b>'+esc(o.title)+'</b></td><td>'+(state==='대상 아님'?'<span class="pill neutral">대상 아님</span>':pill(state))+(ai.length?' <small>'+ai.length+'건</small>':'')+'</td><td>'+esc(grades||'—')+'</td><td>'+(events.length?pill('발생 '+events.length+'건'):ds.some(d=>d.outcome==='중복 억제')?'중복 억제':'미발생')+'</td><td>'+(uniq(messages.map(m=>m.state)).map(pill).join(' ')||'미발행')+'</td></tr>'}).join('')
return '<section class="rawList">'+headline+'<div class="scroll"><table><thead><tr><th>수집 시각</th><th>에이전트</th><th>수집 내용</th><th>AI 판단 상태</th><th>판정 결과</th><th>이벤트</th><th>전달 상태</th></tr></thead><tbody>'+body+'</tbody></table></div></section><section id="rawDetail">'+rawDetail(current)+'</section>'}
function rawDetail({o,ds,ai,events,messages,state}){
let buttons=['수집 원문','AI 판단 내역 '+ai.length,'발생 이벤트 '+events.length,'메시지 전달 이력 '+messages.length].map((s,i)=>btn('pane:'+i,s,i===pane?'primary':'')).join('')
let body=''
if(!pane){
const {grade,aiState,issue,...raw}=o
body=info([['수집 원문',o.body],['출처',o.agent+' · '+o.src+' / '+(agent(o.agent)?.target||'—')],['수집 시각',stamp(o.t)],['원본 URL',o.url||'제공되지 않음'],['AI 판단',ai.length?ai.map(d=>d.grade+' · '+d.reason).join('\n'):state],['전달 토픽',uniq(messages.map(m=>m.topic+' · '+m.state)).join('\n')||'없음']])+
'<details><summary>수집 데이터 JSON</summary><pre>'+esc(JSON.stringify(raw,null,2))+'</pre></details>'}
if(pane===1){
body=ai.map(d=>'<div class="entry">'+bar(d.key+' · '+d.rule.name+' / '+d.grade,btn('d:'+d.key,'판단 상세 · 평가'))+info([['판정 시각',stamp(d.t)],['분류 사유',d.reason],['판정 후 처리',d.outcome],['모델 · 버전',d.model+' · 프롬프트 v'+d.pv],['사용량',d.tokens+' 토큰 · $'+d.cost],['운영자 평가',d.feedback||'없음']])+'<details><summary>프롬프트와 응답 원문</summary>'+info([['프롬프트',d.prompt],['모의 응답',JSON.stringify({등급:d.grade,근거:d.reason})]])+'</details></div>').join('')||'<p>'+esc(state)+' · '+esc(o.issue||'이 원문에 적용된 AI 판단이 없습니다.')+'</p>'
if(o.src==='경제뉴스'&&o.grade&&state!=='대상 아님')body+='<div class="line pad">'+btn('reviewRaw',ai.length?'재판단 모의':'판단 완료 모의')+'<small>판단 결과만 추가하며 이벤트와 메시지는 발행하지 않습니다.</small></div>'}
if(pane===2){
body=ds.map(d=>{
const linked=events.filter(e=>e.dec===d.key)
return '<div class="entry">'+bar(d.rule.name+' · '+d.outcome,btn('d:'+d.key,'판정 근거'))+info([['조건',d.rule.code+' v'+d.rule.ver+' · '+d.rule.type+' / '+d.rule.cond],['판단 근거',d.reason],['처리 결과',linked.length?linked.length+'건 발생':d.outcome==='중복 억제'?'동일 사건 중복 제한 '+d.rule.min+'분 적용':d.outcome]])+linked.map(e=>btn('e:'+e.key,e.key+' · '+stamp(e.t)+' · '+e.title,'feed')).join('')+'</div>'}).join('')||'<p>발생한 이벤트나 평가된 조건이 없습니다.</p>'}
if(pane===3){
body=messages.map(m=>'<div class="entry">'+bar(m.key+' · '+m.state,btn('m:'+m.key,'전달 상세'))+info([['이벤트 번호',m.ev],['수신 대상',m.to],[m.state==='발행 실패'?'시도한 토픽':'발행 토픽',m.topic],['제목',m.title],['전송 내용',m.body],['전달 이력',m.trail.map(([t,s])=>stamp(t)+' '+s).join(' → ')]])+'<details><summary>메시지 JSON</summary><pre>'+esc(JSON.stringify({eventId:m.ev,title:m.title,body:m.body},null,2))+'</pre></details></div>').join('')||'<p>발행한 메시지가 없습니다. '+esc(ds.length?uniq(ds.map(d=>d.outcome)).join(' · '):state)+'</p>'}
return '<div class="line pad rawTabs">'+buttons+'</div><h3>'+esc(o.key+'　·　'+o.title)+'</h3>'+body}
function rawRefresh(){
const scroller=$('.rawList .scroll'),top=scroller?.scrollTop||0,left=scroller?.scrollLeft||0
$('#results').innerHTML=content()
$('.rawList .scroll')?.scrollTo(left,top)}
function aiDetail(d){
let {o,e,m,state,published,why}=trace(d)
let body=info([['수집 에이전트',o.agent+' · '+o.src+' / '+(agent(o.agent)?.target||'')],['판정 시각',stamp(d.t)],['수집 제목',d.title],['입력 원문',o.body],['AI 판정',d.grade],['분류 사유',d.reason],['적용 기준',d.rule.name+' v'+d.rule.ver+' · '+d.rule.cond],['처리 결과',e?e.key+' · 발생':why]])
body+='<h3>EMQX 알림 전달</h3>'+info(m?[
['메시지',m.key+' · '+state],['수신 대상',m.to],[published?'발행 토픽':'시도한 토픽',m.topic],['발행 시각',published?stamp(published[0]):'발행 실패'],
[published?'전송 제목':'전송 시도 제목',m.title],[published?'전송 본문':'전송 시도 본문',m.body],
['전달 이력',m.trail.map(([t,s])=>stamp(t)+' '+s).join(' → ')]
]:[['전달 상태',state],['미발행 사유',why],['토픽 · 전송 내용','없음']])
if(m)body+='<details><summary>메시지 원문 JSON</summary><pre>'+esc(JSON.stringify({eventId:m.ev,title:m.title,body:m.body},null,2))+'</pre></details>'
body+='<details><summary>AI 모델 · 프롬프트 · 응답 원문</summary>'+info([['모델',d.model],['프롬프트 v'+d.pv,d.prompt],['모의 응답',JSON.stringify({등급:d.grade,근거:d.reason})],['사용량',d.tokens+' 토큰 · $'+d.cost+' · 820ms']])+'</details>'+field('feedback','운영자 평가 및 정정 의견',d.feedback||'')
modal(d.key+' · '+d.grade+' 판정',body,btn('x:'+o.key,'수집 원문')+btn('r:'+d.rule.code,'현재 정의')+(e?btn('e:'+e.key,'발생 이벤트'):'')+(m?btn('m:'+m.key,'전달 상세'):'')+btn('feedback:'+d.key,'평가 저장','primary'))}
function content(){
let A=S.agents,D=S.decisions,E=S.events,M=S.messages,AI=D.filter(x=>x.ai),t=id*10+tab
switch(t){
case 2010:return overview()
case 2011:return agelist(query(A.filter(a=>!start||a.expected&&healthyAgent(a)===(start==='ok'))))
case 2012:return table('ID|역할|인증 상태|API 만료|최근 확인',query(A).map(a=>['a:'+a.code,a.code,esc(a.role),pill(a.state==='인증 실패'?'인증 실패':a.days<0?'API 만료':a.days<=S.days?'만료 임박':a.beat?'정상':'미확인'),a.days<0?'만료됨':'D-'+a.days,age(a.beat)]))
case 2013:return table('ID|역할|금일 수집|처리량 비중|최근 성공',query(A).map(a=>['a:'+a.code,a.code,esc(a.role),fmt(a.count),'<meter min="0" max="'+Math.max(1,A.reduce((s,x)=>s+x.count,0))+'" value="'+a.count+'"></meter>',age(a.success)]))
case 2020:return rawList()
case 2032:return table('판정 ID|시각|원문|정의|판단|결과',query(D,x=>x.outcome).map(x=>['d:'+x.key,x.key,time(x.t),esc(x.title),esc(x.rule.name)+' v'+x.rule.ver,esc(x.grade||x.rule.type),pill(x.outcome)]))
case 2021:return card('뉴스 분류 · v'+S.pv,info([['모델',S.model],['프롬프트',S.prompt]])+table('판본|변경 시각|모델|이전 지침',S.versions.map(v=>[null,'v'+v.ver,stamp(v.t),esc(v.model),esc(v.prompt)])),btn('model','설정 변경'))
case 2022:return card('모의 호출 비용',info([['호출',AI.length+'건'],['토큰',fmt(AI.reduce((s,x)=>s+x.tokens,0))],['예시 비용','$'+AI.reduce((s,x)=>s+x.cost,0).toFixed(4)]])+table('판정|모델|토큰|비용 (USD)|평가',AI.map(d=>['d:'+d.key,d.key,d.model,d.tokens,d.cost,esc(d.feedback||'평가 전')])))
case 2030:return table('정의 ID|이벤트명|감지 소스|판단 방식|조건|판본|상태',query(S.rules,x=>x.on?'활성':'비활성').map(r=>['r:'+r.code,r.code,esc(r.name),r.src,r.type,esc(r.cond),'v'+r.ver,pill(r.on?'활성':'비활성')]))
case 2031:return table('이벤트|발생 시각|이벤트명|원문|수신처|전달 상태',query(E,x=>x.rule.to).map(e=>['e:'+e.key,e.key,stamp(e.t),esc(e.rule.name),esc(e.title),e.rule.to,pill(M.find(m=>m.ev===e.key)?.state)]))
case 2033:return table('정의 ID|저장 일시|판본|이름|조건|상태',query(S.changes).map(r=>['v:'+r.code+':'+r.ver,r.code,stamp(r.t),'v'+r.ver,esc(r.name),esc(r.cond),pill(r.on?'활성':'비활성')]))
case 2040:return table('메시지|발행 시각|토픽|대상|시도|상태',query(M).map(m=>['m:'+m.key,m.key,time(m.t),esc(m.topic),m.to,m.tries,pill(m.state)]))
case 2041:return table('정의|토픽|구독 대상|발행 요청|수신 확인',query(S.rules).map(r=>['r:'+r.code,r.code,esc(r.topic),r.to,M.filter(m=>m.topic===r.topic).length,M.filter(m=>m.topic===r.topic&&m.state==='수신 확인').length]))
case 2042:return card('EMQX · 개발 브로커',info([['연결',S.online?'정상':'끊김'],['발행 실패',M.filter(m=>m.state==='발행 실패').length],['수신 대기',M.filter(m=>m.state==='수신 대기').length]]),btn('broker',S.online?'연결 끊김 모의':'재연결'))
case 2050:return table('에이전트|감지 시각|장애 내용|상태|조치 근거',query(S.faults).map(f=>['a:'+f.agent,f.agent,stamp(f.t),esc(f.text),pill(f.state),esc(f.memo||'—')]))
case 2051:return logs(query(S.logs,l=>l.level))
case 2052:return card('정기 점검 기준',info([['자동 점검',S.auto?'켜짐':'꺼짐'],['주기',S.interval+'초'],['신호 중단',S.limit+'초 초과'],['수집 정체',S.stale+'초 초과'],['인증 경고',S.days+'일 전'],['알림 대상',S.recipient]]),btn('settings','설정 변경'))
case 2053:return card('기존 검토 화면',RAIL[1][1].map(([k],i)=>'<p><a href="'+k+'.html?review">'+['서버 운영 현황','판정 근거 검토','홍보물 심사','발행과 도착 대조','답변 검토 대기함'][i]+' ↗</a></p>').join(''))}}
const found=(a,k)=>a.find(x=>x.key===k),rule=k=>S.rules.find(r=>r.code===k)
function draw(){
tab=Number(location.hash.slice(1))||0;if(!tabs[id][tab])tab=0
const t=id*10+tab,filters=({2011:uniq(S.agents.map(a=>a.state)),2030:['활성','비활성'],2031:['챗봇','인트라넷','개발자'],2032:['발생','조건 불일치','중복 억제'],2040:['발행 실패','수신 대기','수신 확인'],2050:['미조치','복구'],2051:['INFO','WARN','ERROR']})[t]
root.innerHTML=`<header>${btn('menu','☰')}<strong>C# 업무서버</strong><span></span><small>개발 · 모의 운영</small>${pill('DB 연결')}${pill(S.online?'EMQX 연결':'EMQX 중단')}${btn('reset','초기화')}</header>
<article><div class="line"><h1 data-nid="sc${id}-title">${RAIL[1][1][id-201][1]}</h1><span></span>${btn('scan','상태 점검')+btn('input','＋ 수집 모의','primary')}</div>
<nav>${RAIL[1][1].map(([k],i)=>`<a class="${k==id?'active':''}" href="${k}.html">${['종합관제','데이터 · AI','이벤트','EMQX','시스템'][i]}</a>`).join('')}</nav>
<div class="line tabs">${tabs[id].map((t,i)=>btn('tab:'+i,t,i===tab?'selected':'')).join('')}<span></span>${t===2011?btn('newAgent','＋ 예정 등록','primary'):t===2030?btn('newRule','＋ 정의 등록','primary'):''}</div>
<div role="status" id="result">${esc(msg)}</div>
${t===2020?aiFilters():[2010,2021,2022,2042,2052,2053].includes(t)?'':`<div class="line filters"><input id="search" placeholder="번호 · 제목 · 내용 검색" value="${esc(q)}">${filters?sel('filter','',['',...filters],filter,['전체',...filters]):''}${btn('clear','조회 초기화')}<small>행을 선택하면 상세 내용을 확인할 수 있습니다.</small></div>`}
<div id="results">${content()}</div></article><dialog></dialog>`
if(t===2020)for(let el of root.querySelectorAll('.rawFilters select,.rawFilters input[type=date]'))el.onchange=()=>{
rawFilters[el.id]=el.value;$('#results').innerHTML=content()}
if($('#search'))$('#search').oninput=e=>{q=e.target.value;$('#results').innerHTML=content()}
if($('#filter'))$('#filter').onchange=e=>{filter=e.target.value;start=0;$('#results').innerHTML=content()}
save()}
function modal(t,body,actions=''){
let d=$('dialog');d.innerHTML=bar(t,btn('close','닫기'))+'<div class="body">'+body+'</div><div id="error"></div><div class="line pad">'+actions+'</div>';if(!d.open)d.showModal();d.scrollTop=0}
const val=k=>$('#'+k).value.trim(),error=m=>$('#error').textContent=m
function finish(m){msg=m;save();draw()}
function navigate(k,i,f=''){
if(k!==id){location.href=k+'.html#'+i;return}
filter=f;start=0;q='';msg='';history.replaceState(null,'','#'+i);draw()}
function details(k,x,v){
let a=agent(x),r=rule(x)
if(k==='a'){
let guidance={'미구동':'시작 신호 없음 · 예약 장비와 실행 서비스 확인','응답 중단':'프로세스 종료 또는 네트워크 단절 확인','수집 정체':'신호 정상 · 마지막 조회 성공과 작업 스레드 확인','인증 실패':'비밀번호 변경, 계정 잠금 또는 토큰 거부 가능 · 원인 확인 필요','API 만료':'만료된 API 인증 갱신 후 연결 재시험','만료 임박':'인증 만료 전 갱신 예약','점검 중지':'운영자가 중지한 인스턴스'}[a.state]||'특이 사항 없음'
modal(a.code+' · '+a.role,info([['상태',a.state],['점검 지침',guidance],['장비',a.host],['담당 대상',a.target],['가동 예정',a.expected?'예':'아니요'],['마지막 신호',age(a.beat)],['마지막 조회 성공',age(a.success)],['API 잔여일',a.days]])+
field('memo','조치 기록','')+sel('sim','장애 상황 선택',['미구동','응답 중단','수집 정체','인증 실패','API 만료','만료 임박'],a.state),
btn('simulate:'+x,'장애 모의')+btn('stop:'+x,'개별 중지','',!a.expected)+btn('boot:'+x,a.expected?'재시작 요청':'시작 요청')+btn('fix:'+x,'조치 후 정상 확인','primary'))
}
if(k==='x'){
let o=found(S.data,x)
modal(o.key+' · 수집 원문',info([['수집 시각',stamp(o.t)],['에이전트',o.agent],['출처',o.src],['제목',o.title],['본문',o.body]])+'<h3>연결된 판단</h3>'+S.decisions.filter(d=>d.raw===x).map(d=>btn('d:'+d.key,d.rule.name+' · '+d.outcome)).join(''),btn('a:'+o.agent,'에이전트 보기'))}
if(k==='d'){
let d=found(S.decisions,x),o=found(S.data,d.raw),e=S.events.find(e=>e.dec===x)
if(d.ai)return aiDetail(d)
modal(d.key+' · '+d.outcome,info([['시각',stamp(d.t)],['적용 정의',d.rule.code+' · '+d.rule.name+' v'+d.rule.ver],['입력 원문',o.body],['판단 근거',d.reason],['최종 처리',d.outcome],...(d.ai?[['모델',d.model],['프롬프트 v'+d.pv,d.prompt],['모의 응답',JSON.stringify({등급:d.grade,근거:d.reason})],['사용량',d.tokens+' 토큰 · $'+d.cost+' · 820ms']]:[]),['이벤트',e?.key||'생성 안 함']])+(d.ai?field('feedback','운영자 평가 및 정정 의견',d.feedback||''):''),
btn('x:'+o.key,'수집 원문')+btn('r:'+d.rule.code,'현재 정의')+(e?btn('e:'+e.key,'발생 이벤트'):'')+(d.ai?btn('feedback:'+x,'평가 저장','primary'):''))}
if(k==='e'){
let e=found(S.events,x),m=S.messages.find(m=>m.ev===x)
modal(e.key+' · '+e.rule.name,info([['시각',stamp(e.t)],['제목',e.title],['내용',e.body],['정의 판본',e.rule.code+' v'+e.rule.ver],['토픽',m.topic],['대상',m.to],['전달 결과',m.state]]),btn('x:'+e.raw,'원문')+btn('d:'+e.dec,'판단 근거')+btn('m:'+m.key,'메시지 전달 →','primary'))}
if(k==='m'){
let m=found(S.messages,x),e=found(S.events,m.ev)
modal(m.key+' · '+m.state,info([['대상',m.to],['토픽',m.topic],['전송 내용',JSON.stringify({eventId:m.ev,title:m.title,body:m.body})],['전달 경과',m.trail.map(([t,s])=>stamp(t)+' '+s).join(' → ')]])+'<p>챗봇 수신과 방송 채팅 송출은 별개입니다.</p>',
btn('e:'+m.ev,'이벤트')+(m.state==='발행 실패'?btn('retry:'+x,'재발행','primary'):m.state==='수신 대기'?btn('ack:'+x,'수신 확인 모의','primary'):m.to==='챗봇'?link(e.rule.src==='종목 시세'?313:e.rule.src==='경제지표'?308:310,0,'챗봇 알림 확인 →'):''))}
if(k==='v'){
let old=S.changes.find(y=>y.code===x&&y.ver==v);modal(old.code+' v'+v,info([['이름',old.name],['조건',old.type+' · '+old.cond],['토픽',old.topic],['수신처',old.to],['중복 제한',old.min+'분'],['활성',old.on?'예':'아니요']]),btn('r:'+x,'현재 정의'))}
if(k==='r'||k==='newRule'){
r=r||{name:'',src:'경제뉴스',type:'키워드',cond:'',topic:'grind/event/',to:'챗봇',min:30,on:true}
modal(r.code?r.code+' · 정의 v'+r.ver:'이벤트 정의 등록','<div class="form">'+field('title','이벤트명',r.name)+sel('src','감지 소스',srcs,r.src)+sel('type','판단 방식',['AI','키워드','하향 돌파','상향 돌파','상태','시간'],r.type)+field('cond','조건 · 등급 / 키워드 / 남은 초',r.cond)+field('topic','EMQX 토픽',r.topic)+sel('to','수신 대상',['챗봇','인트라넷','개발자'],r.to)+field('min','동일 제목 중복 제한 (분)',r.min,'number')+sel('enabled','사용 여부',['활성','비활성'],r.on?'활성':'비활성')+'</div><p>AI 등급은 긴급·일반·중복 중 선택합니다. 시세 비교는 전일 고저점을 기준으로 합니다.</p><div id="samples"></div><p id="testout"></p>',btn('test','과거 원문 테스트')+btn('saveRule:'+(x||''),'정의 저장','primary'))
$('#src').onchange=()=>{let a=S.data.filter(o=>o.src===val('src'));$('#samples').innerHTML=sel('raw','테스트 대상',a.map(o=>o.key),'',a.map(o=>o.key+' · '+o.title));$('#testout').textContent=''}
$('#src').onchange()
}}
function readRule(){
let type=val('type'),src=val('src'),cond=val('cond')
if(type.includes('돌파')){if(src!=='종목 시세')return error('종목 시세를 선택하세요.')&&null;cond=type==='하향 돌파'?'전일 저점':'전일 고점'}
if(type==='AI'&&(src!=='경제뉴스'||!['긴급','일반','중복'].includes(cond))){error('모의 AI 판단은 경제뉴스와 지정 등급을 사용합니다.');return}
if(!val('title')||!cond||!val('min')||+val('min')<0||!/^grind\/event\/[\w가-힣/-]+$/.test(val('topic'))||type==='시간'&&!(+cond>=0)){error('이름, 조건, 중복 제한과 토픽 경로를 확인하세요.');return}
return {name:val('title'),src,type,cond,topic:val('topic'),to:val('to'),min:+val('min'),on:val('enabled')==='활성'}}
function scan(){
for(const a of S.agents.filter(a=>a.expected)){
if(a.beat!=null&&a.beat<=S.limit)a.lastSignal=Date.now()-a.beat*1000
let status=a.beat===null?'미구동':a.beat>S.limit?'응답 중단':a.days<0?'API 만료':a.state==='인증 실패'?'인증 실패':a.success>S.stale?'수집 정체':a.days<=S.days?'만료 임박':'정상'
if(a.state!==status){a.state=status;if(status!=='정상')alertAgent(a)}
}
let text='예정 '+S.agents.filter(a=>a.expected).length+'대 점검 · 확인 필요 '+S.agents.filter(a=>a.expected&&a.state!=='정상').length+'대'
log('INFO',text);return text}
root.onclick=e=>{
let el=e.target.closest('[data-cmd]');if(!el||el.disabled)return
let [k,x,v,z]=el.dataset.cmd.split(':'),a=agent(x)
if(k==='raw'){
picked=x
root.querySelectorAll('.rawList tbody tr').forEach(row=>row.setAttribute('aria-selected',String(row.dataset.cmd==='raw:'+x)))
$('#rawDetail').innerHTML=rawDetail(bundle(found(S.data,picked)));return}
if(k==='pane'){pane=Number(x);$('#rawDetail').innerHTML=rawDetail(bundle(found(S.data,picked)));return}
if(k==='reviewRaw'){
const o=found(S.data,picked),rule=S.rules.find(r=>r.src===o.src&&r.type==='AI'&&r.on)
if(!rule){$('#result').textContent='활성 AI 정의가 없습니다.';return}
const recheck=S.decisions.some(d=>d.ai&&d.raw===picked)
S.decisions.unshift({...decide(rule,o),key:'DEC-'+(S.decisions.length+1),raw:picked,title:o.title,t:Date.now(),rule:{...rule},outcome:'검토 전용 · 미발행',model:S.model,prompt:S.prompt,pv:S.pv,tokens:326,cost:0.0024,recheck})
const note=picked+' · '+(recheck?'재판단':'판단 완료')+' · 검토용 결과만 추가했습니다.'
log('INFO',note);delete o.aiState;delete o.issue;save()
$('#result').textContent=note;rawRefresh();return}
if(k==='menu')return document.body.classList.toggle('toggle')
if(k==='reset'){if(confirm('업무서버 모의 데이터와 챗봇의 모의 알림을 초기화할까요?')){sessionStorage.removeItem(key);location.reload()}return}
if(k==='close'){ $('dialog').close();if(id===202&&!tab)return rawRefresh();$('#results').innerHTML=content();return}
if(k==='go')return navigate(+x,+v,z)
if(k==='select'){
const scroll=$('.overview .scroll'),top=scroll.scrollTop,left=scroll.scrollLeft
S.selectedAgent=x;save();$('#results').innerHTML=content()
$('.overview .scroll').scrollTo(left,top);return}
if(k==='health'){navigate(201,1);start=x;msg=x==='ok'?'정상 가동 중인 에이전트 · 만료 임박 포함':'비정상 에이전트 · 계획된 점검 중지 제외';return draw()}
if(k==='tab'||k==='clear'){rawFilters={};picked='';pane=0;return navigate(id,k==='tab'?+x:tab)}
if(k==='scan')return finish(scan())
if(k==='input')return modal('실시간 수집 모의',sel('sample','수집할 자료',sources.map((_,i)=>i),11,sources.map(([a,t])=>S.agents[a].role+' · '+t))+'<p>활성 정의를 적용하고 결과를 기록합니다. 같은 사건을 반복하면 중복 제한을 확인할 수 있습니다.</p>',btn('ingest','수집 및 판정','primary'))
if(k==='ingest'){
let o=sample(+val('sample'))
if(!['정상','만료 임박'].includes(agent(o.agent).state))return error(o.agent+' 장애를 먼저 조치하세요.')
let ds=ingest(o);if(id===202&&!tab){picked=o.key;pane=0}agent(o.agent).count++;agent(o.agent).lastSignal=o.t;agent(o.agent).beat=0;agent(o.agent).success=0;save()
return modal('수집 및 판단 결과',info([['원문',o.title],['판정',ds.map(d=>d.rule.name+' · '+d.outcome).join(' / ')||'활성 정의 없음']]),btn('x:'+o.key,'원문')+ds.map(d=>btn('d:'+d.key,d.key+' · '+d.outcome,'primary')).join('')+btn('refresh','목록 갱신'))}
if(k==='refresh')return finish('최신 처리 내역을 반영했습니다.')
if(k==='newAgent')return modal('가동 예정 에이전트 등록',field('host','장비','WIN-03')+sel('role','전담 수집 역할',srcs.slice(0,-1),'네이버 카페')+field('target','수집 대상',''),btn('add','등록','primary'))
if(k==='add'){
if(!val('host')||!val('target')||S.agents.some(a=>a.role===val('role')&&a.target===val('target')))return error('장비와 중복되지 않는 수집 대상을 입력하세요.')
let row={code:'AG-'+(S.agents.length+1),role:val('role'),host:val('host'),target:val('target'),state:'미구동',expected:true,beat:null,success:null,count:0,days:90}
S.agents.push(row);alertAgent(row);return finish(row.code+' 등록 · 시작 신호 대기')}
if(['stop','boot','fix','simulate'].includes(k)){
let memo=val('memo')
if(k==='fix'&&!memo)return error('복구 근거를 입력하세요.')
if(k==='simulate'){
let s=val('sim');Object.assign(a,{state:s,beat:s==='미구동'?null:s==='응답 중단'?S.limit+10:4,success:s==='미구동'?null:s==='수집 정체'?S.stale+10:13,days:s==='API 만료'?-1:s==='만료 임박'?1:90,expected:true});alertAgent(a)}
if(k==='stop'){a.expected=false;a.state='점검 중지';a.beat=null}
if(k==='boot'){a.expected=true;a.state='시작 대기';a.beat=null;a.success=null}
if(k==='fix'){Object.assign(a,{expected:true,state:'정상',days:90,beat:1,success:2});S.faults.filter(f=>f.agent===x&&f.state==='미조치').forEach(f=>Object.assign(f,{state:'복구',memo:time()+' '+memo}))}
if(k==='simulate'||k==='fix')a.lastSignal=a.beat==null?null:Date.now()-a.beat*1000
log('INFO',x+' · '+a.state+' '+memo);return finish(x+' · '+a.state)}
if(k==='test'||k==='saveRule'){
let r=readRule();if(!r)return
if(k==='test'){let o=found(S.data,val('raw'));if(!o)return error('이 출처의 표본이 없습니다.')
let d=decide(r,o);$('#error').textContent='';$('#testout').textContent=(d.pass?'일치':'불일치')+' · '+d.reason+' · 발행 없는 테스트';return}
let old=rule(x)
if(old){if(!S.changes.some(y=>y.code===x&&y.ver===old.ver))S.changes.unshift({...old,t:Date.now()});Object.assign(old,r,{ver:old.ver+1});r=old}
else{r.ver=1;r.code='EVT-'+String(S.rules.length+1).padStart(3,'0');S.rules.push(r)}
S.changes.unshift({...r,t:Date.now()});log('INFO',r.code+' 정의 저장');return finish(r.code+' v'+r.ver+' 저장 완료')}
if(k==='model')return modal('모의 모델과 프롬프트',sel('model','모델',['뉴스 분류 모델 A','뉴스 분류 모델 B'],S.model)+'<label>분류 지침<textarea id="prompt">'+esc(S.prompt)+'</textarea></label><p>화면 검토용 고정 응답을 사용합니다. 실제 AI 호출은 없습니다.</p>',btn('saveModel','새 판본 저장','primary'))
if(k==='saveModel'){if(!val('prompt'))return error('지침을 입력하세요.');S.versions.unshift({ver:S.pv++,model:S.model,prompt:S.prompt,t:Date.now()});S.model=val('model');S.prompt=val('prompt');return finish('다음 판정부터 새 판본을 기록합니다.')}
if(k==='feedback'){found(S.decisions,x).feedback=val('feedback');return finish('원 판정을 유지하고 운영자 평가를 저장했습니다.')}
if(k==='broker'){S.online=!S.online;let text='EMQX '+(S.online?'재연결':'연결 중단');log(S.online?'INFO':'ERROR',text);return finish(text)}
if(k==='retry'||k==='ack'){
let m=found(S.messages,x)
if(!S.online)return error('EMQX 재연결이 필요합니다.')
if(k==='retry'){if(m.state!=='발행 실패')return;m.state='수신 대기';m.tries++}
else{if(m.state!=='수신 대기')return;m.state='수신 확인'}
m.trail.push([Date.now(),m.state]);log('INFO',m.key+' · '+m.state);save();draw();return details('m',x)}
if(k==='settings')return modal('점검 기준 변경','<div class="form">'+field('limit','신호 중단 (초)',S.limit,'number')+field('stale','수집 정체 (초)',S.stale,'number')+field('days','만료 예고 (일)',S.days,'number')+field('interval','점검 주기 (초)',S.interval,'number')+field('recipient','장애 수신 담당',S.recipient)+sel('auto','정기 점검',['켜짐','꺼짐'],S.auto?'켜짐':'꺼짐')+'</div>',btn('set','저장','primary'))
if(k==='set'){let ks=['limit','stale','days','interval'];if(!val('recipient')||ks.some(t=>!(+val(t)>0)))return error('담당자와 양수 기준값을 입력하세요.')
ks.forEach(t=>S[t]=+val(t));S.recipient=val('recipient');S.auto=val('auto')==='켜짐';return finish(scan())}
details(k,x,v)}
window.onhashchange=()=>{rawFilters={};pane=0;picked='';q=filter=msg='';start=0;draw()}
let last=Date.now()
setInterval(()=>{if(S.auto&&Date.now()-last>=S.interval*1000&&!$('dialog').open){last=Date.now();finish(scan())}},1000)
draw()
})()
