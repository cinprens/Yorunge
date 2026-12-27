(() => {
    const tool = toolList.find(t=>t.id===document.body.dataset.tool);
    const main = document.querySelector('main');
    const {fields} = tool;
    const el = (parent,tag,text,style) => {
        const n=document.createElement(tag);
        if (style) n.className=style;
        if (text!=null) n.textContent=text;
        parent.append(n);
        return n;
    };
    function button(parent,name,action,style) {
        const b=el(parent,'button',name,style);
        b.type='button';
        b.onclick=action;
        return b;
    }
    document.title=tool.name;
    el(main,'p',tool.purpose.split(/\s+Girdi\b/)[0],'lead');
    const grid=el(main,'div',null,'grid');
    const controls=fields.map(f => {
        const choice=f.type==='select', multiline=f.type==='textarea';
        const field=el(grid,'label',null,multiline || fields.length===1 ? 'wide' : '');
        el(field,'span',f.label);
        const c=el(field,choice?'select':multiline?'textarea':'input');
        c.name=f.key;
        if (choice) {
            el(c,'option','Seç…').value='';
            for (const [k,label] of f.options) el(c,'option',label).value=k;
        } else {
            if (['date','time'].includes(f.type)) c.type=f.type;
            c.placeholder='Örn. '+f.example;
            c.maxLength=multiline ? 65536 : numeric(f) ? 40 : 8192;
            c.autocomplete='off';
            c.spellcheck=false;
        }
        return c;
    });
    const actions=el(main,'div',null,'actions');
    button(actions,'Çalıştır',calculate,'primary').id='run';
    button(actions,'Örneği dene',()=>fill(fields.map(f=>f.example)),'secondary').id='example';
    button(actions,'Temizle',()=>{
        controls.forEach(c=>{c.value='';});
        reset();
        controls[0].focus();
    },'clear').id='clear';
    const message=el(main,'div',null,'message');
    message.setAttribute('role','alert');
    const results=el(main,'div',null,'results');
    results.setAttribute('aria-live','polite');
    if (tool.note) el(main,'p',tool.note,'note');
    if (fields.some(numeric)) el(main,'p','Binlik ayırıcı kullanma. Ondalık için virgül yazabilirsin.','hint');
    function reset() {
        message.textContent='';
        results.replaceChildren();
    }
    function copy(node,b) {
        const range=document.createRange();
        range.selectNodeContents(node);
        const selection=window.getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        let done=false;
        try { done=document.execCommand('copy'); } catch {}
        if (done) selection.removeAllRanges();
        b.textContent=done?'Kopyalandı':'Seçildi · ⌘C';
        setTimeout(()=>{b.textContent='Kopyala';},2400);
    }
    function calculate() {
        reset();
        try {
            for (const c of controls) if (c.maxLength>0 && c.value.length>c.maxLength)
                throw new Error('Girdi çok uzun. Daha kısa bir metin kullan.');
            const rows=compute(tool,controls.map(c=>c.value));
            rows.forEach(([label,value],i)=>{
                const row=el(results,'section',null,i===0?'featured':'');
                const header=el(row,'div',null,'head');
                el(header,'span',label);
                const text=String(value);
                const long=text.includes('\n') || text.length>55;
                const output=el(row,'pre',text,long?'long':'short');
                if (text) button(header,'Kopyala',e=>copy(output,e.currentTarget),'copy');
                if (tool.id==='std-renk' && /^#[a-f0-9]{6}$/i.test(text))
                    el(header,'i').style.backgroundColor=text;
            });
        } catch(e) {
            results.replaceChildren();
            message.textContent=e.message || 'Değerleri kontrol et.';
        }
    }
    function fill(parts) {
        reset();
        if (parts.length!==fields.length) {
            message.textContent='Girdi alanlarla eşleşmedi. Değerleri kontrol edip elle girebilirsin.';
            return;
        }
        fields.forEach((f,i)=>{
            const c=controls[i];
            c.value=numeric(f)||f.type==='select'?parts[i].trim():parts[i];
        });
        calculate();
    }
    controls.forEach(c=>{
        c.oninput=reset;
        c.onkeydown=e=>{
            if (e.key==='Enter' && !e.isComposing && (c.tagName==='INPUT' || e.metaKey)) {
                e.preventDefault();
                calculate();
            }
        };
    });
    if (window.yorungeInput) fill(unpack(fields,window.yorungeInput));
})();
