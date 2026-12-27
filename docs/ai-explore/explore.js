// 本地交互样本。所有页面共用同一份内存状态，不读写真实资产或凭证。
const $ = id => document.getElementById(id)
const esc = s => String(s).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;')
const providers = ['本地规则','端侧模型','OpenAI','Claude','Gemini','DeepSeek','自定义兼容服务']
const model = i => providers[i] + (i ? '（模拟）' : '')
const modes = ['每 1 小时','每 3 小时','每 6 小时','仅手动']
const records = [...updates,...data]
const ids = new Map(records.map((d,i)=>[d,i]))
let current=0, tab=0, onlyImportant=false
let reminder={enabled:false,time:'08:00',alerts:false}
const publisher = d => d[7].split(' · ')[0]
const publishers = t => [...new Set(records.filter(d => d[1] === t).map(publisher))]
function sourceOptions(t, selected) {
  const names = publishers(t)
  return sourceGroups.map((group, index) => {
    const choices = names.map((name, i) => {
      const item = records.find(d => d[1] === t && publisher(d) === name)
      return item[2] === index ? check('source'+i, selected.includes(name), esc(name)) : ''
    }).join('')
    return choices ? '<h3>'+group+'</h3>'+choices : ''
  }).join('')
}
function preset(t) {
  return {t,name:topics[t],goal:questions[t],enabled:true,period:1,min:65,
    sources:publishers(t),provider:0,approved:false,phase:0,saved:[],rule:null}
}
let agents=topics.map((_,t)=>preset(t))
const choices=(items,value)=>items.map((s,i)=>`<option value="${i}" ${i===value?'selected':''}>${s}</option>`).join('')
const check=(id,on,text)=>`<label><input type="checkbox" id="${id}" ${on?'checked':''}> ${text}</label>`
const action=(text,fn,style='')=>`<button class="${style}" onclick="${fn}">${text}</button>`
const ok=(text,fn)=>action(text,fn,'primary full')
const block=(title,desc,btn='')=>`<div class="row item"><div><b>${title}</b><p>${desc}</p></div>${btn}</div>`
function show(title,body) {
  const sheet=$('sheet')
  sheet.innerHTML=`<div class="row"><h2 id="title">${title}</h2>${action('×','closeSheet()','close')}</div>${body}`
  if(!sheet.open) sheet.showModal()
  sheet.scrollTop=0
}
function closeSheet(){ $('sheet').close() }
function go(i,j=current){
  closeSheet()
  tab=i
  current=j
  onlyImportant=false
  render()
}
function source(a){
  return records.filter(d=>d[1]===a.t && (a.phase===2 || !updates.includes(d)))
}
function feed(a){
  return source(a).filter(d=>a.sources.includes(publisher(d)) && d[3]>=a.min &&
    !(a.phase===2 && a.t===0 && d===data[0]))
}
function status(a){
  return !a.enabled?'已暂停':a.phase===1?'已中断 · 待续跑':a.phase===2?'15:05 已补齐':'14:35 已更新'
}
function render(){
  $('nav').innerHTML=['快讯','研究员','运行与提醒','模型与隐私'].map((s,i)=>action(s,`go(${i})`,tab===i?'active':'')).join('')
  $('app').innerHTML=[home,manager,schedule,privacy][tab]()
}
function chips(){
  return '<div class="chips">'+agents.map((a,i)=>action(esc(a.name),`go(${tab},${i})`,i===current?'active':'')).join('')+action('＋ 新建','edit(-1)')+'</div>'
}
function home(){
  const a=agents[current], list=feed(a).filter(d=>!onlyImportant||d[4])
  return chips()+`<div class="grid"><div>
    <div class="card hero">
      <div class="row"><small>主题研究 · ${model(a.provider)}</small><small>${status(a)}</small></div>
      <h2>${esc(a.goal)}</h2>
      <svg aria-hidden="true" viewBox="0 0 300 72">
        <g fill="none" stroke="#92ebe0" stroke-width="1.4">
          <path d="M12 36H65Q80 36 90 21T112 7H286M65 36H286M65 36Q80 36 90 51T112 65H286" opacity=".55"/>
          ${sourceGroups.map((_,i)=>feed(a).some(d=>d[2]===i)?`<circle cx="${[132,180,232][i]}" cy="${7+i*29}" r="5" fill="#92ebe0"/>`:'').join('')}
          <circle cx="12" cy="36" r="6"/>
        </g>
      </svg>
      <p>${a.sources.length} 个资讯源 · ${feed(a).length} 条证据 · 已存 ${a.saved.length} 份简报</p>
      <div class="row">${action('查看研究简报','report()')}${action('研究设置','edit(current)','secondary')}</div>
    </div>
    <div class="card desktop"><h3>本机任务</h3>
      ${block(status(a),a.enabled?'期望频率 · '+modes[a.period]:'保留历史证据',action('管理','go(2)'))}
      ${block('研究记忆',a.rule?'已观察 · '+a.sources[a.rule-1]:'尚未设置观察条件',action('查看','memory()'))}
    </div>
    </div><div class="card">
      <div class="row"><h2>今日快讯</h2>${action(onlyImportant?'✓ 只看重要':'只看重要','onlyImportant=!onlyImportant;render()',onlyImportant?'primary':'')}</div>
      <small>当地时间 · ${list.length} 条 · 相关度 ≥ ${a.min}</small>
      ${a.phase===1?'<div class="note warn">有一批更新尚未完成。'+action('打开后补齐','go(2)')+'</div>':''}
      ${list.map(d=>`<button class="story item" onclick="detail(${ids.get(d)})">
       <time>${d[0]}</time><section><span class="tag t${d[2]}">${sourceGroups[d[2]]}</span>
       <small>${d[4]?'重要 · ':''}相关度 ${d[3]}</small>
       <h3>${d[5]}</h3><p>${d[6]}</p><small>${d[7]}</small><br><small class="blue">为什么入选 ›</small>
       </section></button>`).join('')||'<p class="note">暂无匹配。可调整关联资讯源、门槛或重要筛选。</p>'}
    </div></div>`
}
function detail(i){
  const d=records[i], a=agents[current]
  show('证据 #'+(i+1),`<h3>${d[5]}</h3><small>${d[0]} · ${d[7]} · 虚构来源</small>
    <p>${d[6]}</p>
    ${d===updates[0]?'<div class="note warn">原公告 #4 中的 12 个月已作废，历史版本仅供核对。</div>':''}
    <div class="note">入选理由 · ${sourceGroups[d[2]]}<br>${d[8]}<br>匹配度 ${d[3]} / 100，超过门槛 ${a.min}。分数不表示涨跌概率。</div>
    <h3>还不能确定什么？</h3><p>${d[9]}</p>
    ${ok('查看研究简报','report()')}${action('设置资讯源观察','memory()','full')}`)
}
function manager(){
  return `<div class="narrow"><div class="card"><div class="row"><h2>我的研究员</h2>${action('＋ 新建','edit(-1)','primary')}</div>
    <p>每个 Agent 独立保存关联资讯源、模型、提醒条件与历史简报。</p></div>
    ${agents.map((a,i)=>`<div class="card"><div class="row"><h2>${esc(a.name)}</h2><small>${status(a)}</small></div>
      <p>${esc(a.goal)}</p>${a.sources.map(name=>`<span class="tag">${esc(name)}</span> `).join('')}
      <p>${model(a.provider)} · ${modes[a.period]} · ${a.saved.length} 份记忆</p>
      <div class="actions">${action('打开快讯',`go(0,${i})`)}${action('配置',`edit(${i})`)}${action('记忆与观察',`current=${i};memory()`)}${action(a.enabled?'暂停':'恢复',`toggle(${i})`)}</div></div>`).join('')}</div>`
}
function toggle(i){ agents[i].enabled=!agents[i].enabled;render() }
function suggest(){
  const t=+$('topic').value
  $('name').value=topics[t]+'研究'
  $('goal').value=questions[t]
  $('tree').innerHTML=sourceOptions(t,publishers(t))
}
function edit(i){
  const a=agents[i]||preset(0)
  show(i<0?'新建研究员':'研究设置',`
    ${i<0?`<label for="topic">样本主题</label><select id="topic" onchange="suggest()">${choices(topics,0)}</select>`:''}
    <label for="name">名称</label><input id="name" maxlength="18" value="${esc(a.name)}">
    <label for="goal">研究问题 · 仅保存在本机</label><input id="goal" maxlength="80" value="${esc(a.goal)}">
    <details class="note"><summary>关联资讯源</summary><div id="tree">${sourceOptions(a.t,a.sources)}</div></details>
    <label for="min">最低相关度</label><select id="min">${choices([65,80,95],[65,80,95].indexOf(a.min))}</select>
    <label for="period">期望刷新频率 · 由系统调度</label><select id="period">${choices(modes,a.period)}</select>
    <label for="provider">简报模型</label><select id="provider">${choices(providers.map((_,j)=>model(j)),a.provider)}</select>
    <p>外部模型仅在预览并授权后模拟使用，无需密钥。编辑问题不会改写演示数据。</p>
    <p id="error" class="danger" role="alert"></p>${ok('保存并查看快讯',`save(${i})`)}
    ${i>=0&&agents.length>1?action('删除研究员',`removeAgent(${i})`,'danger full'):''}`)
  if(i<0)suggest()
}
function save(i){
  const t=i<0?+$('topic').value:agents[i].t
  const a=agents[i]||preset(t)
  const sources=publishers(t).filter((_,j)=>$('source'+j).checked)
  const name=$('name').value.trim(),goal=$('goal').value.trim()
  if(!name||!goal||agents.some((v,j)=>v.name===name&&i!==j)){
    $('error').textContent='请填写唯一名称和研究问题，至少保留一个资讯源。';return
  }
  if(a.rule)a.rule=sources.indexOf(a.sources[a.rule-1])+1||null
  Object.assign(a,{name,goal,sources,min:[65,80,95][+$('min').value],period:+$('period').value,
    provider:+$('provider').value,approved:false,phase:a.phase===1?0:a.phase})
  if(i<0)i=agents.push(a)-1
  go(0,i)
}
function removeAgent(i){
  show('删除研究员？','<p>同时移除该研究员的本机记录、模拟授权和观察条件。</p>'+ok('确认删除',`agents.splice(${i},1);go(1,0)`))
}
function report(){
  const a=agents[current], l=feed(a), [x,y]=moves[a.t]
  if(!l.length)return show('研究简报','<p>证据不足，请检查关联资讯源和门槛。</p>'+action('研究设置','edit(current)'))
  const remote=a.provider>1
  const ready=!remote||a.approved
  const title=ready?model(a.provider):'本地规则 · 外部模型未授权'
  show('研究简报',`<small>${title} · 虚构数据</small>
    <h3>${esc(a.goal)}</h3>
    <div class="note">${firms[a.t]}　${x}%　行业　${y}%<br>14:35 较昨收，差值 ${(x-y).toFixed(1)} 个百分点。<br>没有公告前后的分时数据，无法确认波动原因。</div>
    ${a.phase===2?'<p class="note warn">已纳入 15:05 的更新。14:35 之后的事件不能解释此前的价格变化。</p>':''}
    <h3>公开证据与局限</h3>
    ${l.map(d=>`<details><summary>[#${ids.get(d)+1}] ${d[5]}</summary><small>${d[7]} · ${d[0]}</small><p>${d[6]}</p><p>研究路径　${d[8]}</p><p>${d[9]}</p></details>`).join('')}
    ${ready&&a.provider?`<h3>模型摘要 · 模拟</h3><p>最近一次披露 [#${ids.get(l[0])+1}] 涉及${hints[a.t][l[0][2]]}。${l[0][9]}</p>`:''}
    ${!ready?ok('预览外发内容','consent()'):''}
    ${ok('保存当前简报到本机',`archive()`)}
    ${action('记忆与观察','memory()','full')}
    ${action('反馈内容问题','feedback()','full')}`)
}
function feedback(){
  show('反馈内容问题','<p>正式版将允许提交错误引用、违规建议或不当内容。演示不发送反馈。</p>'+action('返回简报','report()'))
}
function archive(){
  const a=agents[current],list=feed(a).map(d=>ids.get(d))
  const p=a.provider>1&&!a.approved?0:a.provider
  const snapshot={list,goal:a.goal,p,stamp:a.phase===2?'15:05':'14:35'}
  if(!a.saved.some(v=>JSON.stringify(v)===JSON.stringify(snapshot)))a.saved.unshift(snapshot)
  render();memory()
}
function memory(){
  const a=agents[current]
  show('记忆与观察',`<p>${esc(a.name)} · 仅限本机</p>
    <label for="rule">当指定资讯源有新证据时标记</label>
    <select id="rule"><option value="0">不观察</option>${a.sources.map((s,j)=>`<option value="${j+1}" ${a.rule===j+1?'selected':''}>${s}</option>`).join('')}</select>
    <p>只匹配后续入选的事件。系统提醒需另行开启。</p>
    ${ok('保存观察条件','setRule()')}
    <h3>已保存的简报 · ${a.saved.length}</h3>
    ${a.saved.map(v=>`<details><summary>${v.stamp} · ${model(v.p)} · ${v.list.length} 条证据</summary>
      <b>${esc(v.goal)}</b>
      ${v.list.map(i=>`<p>${i===3&&a.phase===2?'<b class="danger">已更正，见 #1</b> ':''}#${i+1} ${records[i][5]}<br>${records[i][6]}</p>`).join('')}
      <small>历史快照，不随筛选变化。</small></details>`).join('')||'<p>打开研究简报后可保存本次证据快照。</p>'}
    ${a.saved.length?action('清除已存简报','erase()','danger full'):''}
    ${action('运行与提醒','go(2)','full')}`)
}
function setRule(){
  agents[current].rule=+$('rule').value||null
  go(2)
}
function erase(){show('清除本机简报？',ok('确认清除','agents[current].saved=[];render();memory()'))}
function schedule(){
  const a=agents[current]
  const step=['等待运行','已读入新记录，尚未校验','已校验并保存'][a.phase]
  return chips()+`<div class="narrow"><div class="card">
    <div class="row"><h2>${status(a)}</h2>${action(a.enabled?'暂停':'恢复','toggle(current)')}</div>
    <p>${modes[a.period]} · 上次成功 ${a.phase===2?'15:05':'14:35'} · ${step}</p>
    <div class="note">系统决定何时提供后台时间，可能跳过刷新。打开应用后可补齐遗漏。固定提醒不会启动研究任务。</div>
    ${a.enabled?(a.phase===2?'<p>本轮已完成 · '+(a.result||'无新增')+'</p>'+action('查看最新快讯','go(0)'):ok(a.phase?'模拟打开应用并续跑':'立即探索','run(2)')+
      (!a.phase&&a.period!==3?action('模拟后台中断','run(1)','full'):'')):'<p>暂停期间保留历史，不执行新任务。</p>'}
    ${action('调整频率','edit(current)','full')}
    <small>当前观察 · ${a.rule?a.sources[a.rule-1]:'无'}　</small>${action('设置条件','memory()')}
    </div>
    <div class="card"><h2>本地通知 · 全部研究员</h2>
      ${check('daily',reminder.enabled,'每日提醒我查看')}
      <label for="time">设备当地时间</label><input id="time" type="time" value="${reminder.time}">
      ${check('alerts',reminder.alerts,'成功刷新且命中观察条件时提醒')}
      <p>需系统通知权限。拒绝后仍可使用快讯与研究简报。</p>
      ${ok('保存并预览锁屏提醒','preview()')}
    </div></div>`
}
function run(phase){
  const a=agents[current]
  a.phase=phase
  if(phase===2){
    const d=updates[a.t],hit=feed(a).includes(d)
    a.result=hit?'新增 1 条'+(a.sources[a.rule-1]===publisher(d)?' · 命中观察'+(reminder.alerts?' · 已模拟提醒':' · 仅在本机标记'):''):'新记录未达到筛选条件'
    a.approved=false
  }
  render()
}
function preview(){
  reminder={enabled:$('daily').checked,time:$('time').value||'08:00',alerts:$('alerts').checked}
  render()
  show('锁屏预览 · 模拟',`
    ${reminder.enabled?block('iAssets · '+reminder.time,'打开探索，查看订阅并补齐更新。'):''}
    ${reminder.alerts?block('iAssets · 命中条件时','订阅有更新，请解锁查看。'):''}
    ${!reminder.enabled&&!reminder.alerts?'<p>全部本地提醒已关闭。</p>':''}
    <p>不显示研究主题、证券或金额。演示不会申请系统权限。</p>${ok('完成','closeSheet()')}`)
}
function privacy(){
  const a=agents[current]
  return chips()+`<div class="narrow"><div class="card"><h2>简报模型</h2>
    <p>为当前研究员选择一种方式。所有外部服务均为接口示意，未接入真实服务。</p>
    <label for="choice">当前配置</label><select id="choice" onchange="changeModel(this.value)">${choices(providers.map((_,i)=>model(i)),a.provider)}</select>
    ${a.provider>1?`<div class="note">${a.approved?'已模拟授权本次证据包':'未授权 · 保留本地规则'}<br>仅前台按需调用，可能产生第三方费用。请勿输入真实密钥。</div>
    ${a.approved?action('撤销授权','revoke()','danger full'):ok('预览外发内容','consent()')}`:
    '<div class="note">简报在设备上整理。端侧模型不可用时回退到规则摘要。正式版获取公开信息仍需访问数据源。</div>'}
    ${action('查看研究简报','report()','full')}</div>
    <div class="card"><h2>数据边界</h2>
    ${block('不读取资产','账户、持仓、成本、交易和交易所凭据均不开放给模型。')}
    ${block('仅保存在设备','自定义研究问题、研究记忆和提醒时间不发送给模型。')}
    ${block('管理本机记录','可逐个研究员清除历史。',action('管理','memory()'))}
    </div></div>`
}
function changeModel(value){
  Object.assign(agents[current],{provider:+value,approved:false})
  render()
}
function revoke(){agents[current].approved=false;render();closeSheet()}
function consent(){
  const a=agents[current],l=feed(a)
  if(!l.length)return show('没有可发送的证据','<p>请先调整关联资讯源。</p>')
  show('外发预览 · 模拟',`<h3>接收方 · ${providers[a.provider]}</h3>
    <p>用途为整理本次摘要。主题可能透露研究兴趣。正式接入前须显示实际域名、隐私政策与留存期限，信息缺失时禁止发送。</p>
    <div class="note">公开主题 · ${topics[a.t]}<br>指令 · 仅归纳事实并标明证据编号。
    ${l.map(d=>`<p>#${ids.get(d)+1}　${d[6]}</p>`).join('')}</div>
    <p>不包含自定义文本或资产。切换模型、变更配置、更新证据后重新确认。撤销不会删除服务方已接收的数据。</p>
    ${ok('模拟同意本次摘要','agents[current].approved=true;render();report()')}
    ${action('取消，保留本地规则','revoke();report()','full')}`)
}
render()
