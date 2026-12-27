'use strict';
const toolList = [];
function register(tool) { toolList.push(tool); }
function numeric(field) { return !field.type || ['number','integer'].includes(field.type); }
function metadata(tool) {
    const {id,name,aliases,purpose,fields} = tool;
    if (!fields.length || new Set(fields.map(f=>f.key)).size !== fields.length ||
        fields.some(f => !f.label || !f.key || typeof f.example !== 'string' ||
            (f.type === 'select' && !f.options?.some(([k])=>k === f.example)))) {
        throw new Error('Geçersiz alan · ' + id);
    }
    for (const f of fields) parseValue(f,f.example);
    return {id,name,aliases,purpose,numberCount:fields.every(numeric) ? fields.length : null};
}
function fmt(n,digits=4) {
    if (!Number.isFinite(n)) throw new Error('Sonuç sayı sınırını aşıyor. Değerleri kontrol et.');
    if (n && Math.abs(n) < 0.5 * 10 ** -digits)
        return n.toExponential(3).replace('.',',');
    return (n || 0).toLocaleString('tr-TR',{maximumFractionDigits:digits});
}
function parseValue(f,raw) {
    if (raw === '') throw new Error(f.label + ' alanını doldur.');
    if (!numeric(f)) {
        if (f.type === 'select' && !f.options.some(([k])=>k === raw))
            throw new Error(f.label + ' için bir seçenek belirle.');
        return raw;
    }
    const text=raw.trim();
    if (f.type==='integer' && !/^[+-]?\d+$/.test(text))
        throw new Error(f.label + ' için tam sayı gir. Örneğin bin için 1000 yaz.');
    if (/^[+-]?[1-9]\d{0,2}\.\d{3}$/.test(text))
        throw new Error(f.label + ' belirsiz. Binlik noktayı kaldır veya ondalık için virgül kullan.');
    if (!/^[+-]?(?:\d+(?:[.,]\d+)?|[.,]\d+)$/.test(text))
        throw new Error(f.label + ' için binlik ayırıcı olmadan sayı gir.');
    const n=Number(text.replace(',','.'));
    if (!Number.isFinite(n) || Math.abs(n)>Number.MAX_SAFE_INTEGER || (!n && /[1-9]/.test(text)))
        throw new Error(f.label + ' desteklenen sayı aralığının dışında.');
    if (f.type==='integer' && !Number.isSafeInteger(n))
        throw new Error(f.label + ' tam sayı olmalı.');
    if (n < f.min) throw new Error(f.label + ' en az ' + fmt(f.min) + ' olmalı.');
    if (n > f.max) throw new Error(f.label + ' en fazla ' + fmt(f.max) + ' olmalı.');
    return n;
}
function unpack(fields,input) {
    if (fields.length===1) return [input];
    if (!input.includes('|') && fields.every(numeric)) return input.trim().split(/\s+/);
    // Preserve literal pipes in free text (including JSON string values).
    if (fields[0].type==='textarea' && fields.slice(1).every(f=>numeric(f) || f.type==='select')) {
        const parts=input.split('|');
        if (parts.length>=fields.length) return [parts.splice(0,parts.length-fields.length+1).join('|'),...parts];
    }
    return input.split('|');
}
function compute(tool,values) {
    const v=Object.create(null);
    tool.fields.forEach((f,i)=>{v[f.key]=parseValue(f,values[i]);});
    const rows=tool.run(v);
    if (!Array.isArray(rows) || !rows.length || rows.some(row=>!Array.isArray(row) || !row[0] ||
        row[1] == null || (typeof row[1]==='number' && !Number.isFinite(row[1]))))
        throw new Error('Sonuç üretilemedi. Girdiyi kontrol et.');
    return rows;
}
