(() => {
  'use strict';

  const area = (key, label, example) => ({ key, label, example, type: 'textarea' });
  const text = (key, label, example) => ({ key, label, example, type: 'text' });
  const choice = (key, label, options) => ({ key, label, options, example: options[0][0], type: 'select' });
  const mode = () => choice('mod', 'İşlem', [['kodla', 'Kodla'], ['coz', 'Çöz']]);
  const separator = () => choice('ayrac', 'Sütun ayırıcı', [
    ['virgul', 'Virgül'], ['noktali', 'Noktalı virgül'], ['sekme', 'Sekme']
  ]);
  function fail(message) { throw new Error(message); }
  function read(s, max = 16384) {
    if (typeof s !== 'string' || !s.length) fail('Girdi boş olamaz.');
    if (s.length > max) fail('Girdi çok uzun. En fazla ' + fmt(max, 0) + ' UTF-16 birimi kullan.');
    try { encodeURIComponent(s); } catch (_) { fail('Girdide geçersiz bir Unicode karakteri var.'); }
    return s;
  }
  function output(s) {
    if (s.length > 65536) fail('Sonuç çok uzun. Girdiyi daha küçük parçalara ayır.');
    return s;
  }
  function delimiter(id) {
    if (id === 'virgul') return ',';
    if (id === 'noktali') return ';';
    if (id === 'sekme') return '\t';
    fail('Bir sütun ayırıcı seç.');
  }

  // Use JSON.parse for syntax only. Keep the original numeric tokens so a
  // long integer or an exponent survives both formatting and CSV export.
  function jsonTokens(value) {
    const source = read(value).replace(/^\uFEFF/, '');
    try { JSON.parse(source); } catch (_) { fail('JSON geçersiz. Çift tırnakları, virgülleri ve parantezleri kontrol et.'); }
    const tokens = source.match(/"(?:\\.|[^"\\])*"|[{}\[\],:]|[^ \t\r\n{}\[\],:"]+/g);
    const levels = [];
    tokens.forEach((token, i) => {
      if (token === '{' || token === '[') {
        if (levels.length >= 32) fail('JSON en fazla 32 düzey iç içe olabilir.');
        levels.push(token === '{' ? new Set() : null);
      } else if (token === '}' || token === ']') {
        levels.pop();
      } else if (tokens[i + 1] === ':') {
        const names = levels[levels.length - 1], name = JSON.parse(token);
        if (names.has(name)) fail('Aynı nesnede yinelenen alan adı var. Veri kaybını önlemek için her alana ayrı ad ver.');
        names.add(name);
      }
    });
    return tokens;
  }

  register({
    id: 'yaz-json', name: 'JSON Düzenleyici', aliases: ['JSON güzelleştir', 'JSON sıkıştır'],
    purpose: 'JSON metnini girintili veya tek satırlık biçime getirir. Girdi JSON|mod. Mod duzenle veya sikistir. Örnek {"ad":"Ece","puan":42}|duzenle',
    fields: [area('metin', 'JSON', '{"ad":"Ece","notlar":[80,95],"aktif":true}'),
      choice('mod', 'Biçim', [['duzenle', 'Girintili'], ['sikistir', 'Tek satır']])],
    note: 'Sayılar, alan sırası ve tırnak içindeki boşluklar korunur. Yinelenen alan adları uyarı verir.',
    run(v) {
      const tokens = jsonTokens(v.metin);
      if (v.mod === 'sikistir') return [['Sıkıştırılmış JSON', tokens.join('')]];
      if (v.mod !== 'duzenle') fail('Bir JSON biçimi seç.');
      let depth = 0, result = '';
      const indent = () => '\n' + '  '.repeat(depth);
      tokens.forEach((t, i) => {
        if (t === '{' || t === '[') {
          result += t;
          depth++;
          if (!['}', ']'].includes(tokens[i + 1])) result += indent();
        } else if (t === '}' || t === ']') {
          depth--;
          if (!['{', '['].includes(tokens[i - 1])) result += indent();
          result += t;
        } else if (t === ',') result += ',' + indent();
        else result += t === ':' ? ': ' : t;
      });
      return [['Düzenlenmiş JSON', output(result)]];
    }
  });

  function csvRows(value, sep) {
    const s = read(value).replace(/^\uFEFF/, ''), rows = [];
    let row = [], cell = '', quoted = false, closed = false;
    function endCell() {
      if (row.length >= 128) fail('Tablo en fazla 128 sütun içerebilir.');
      row.push(cell);
      cell = '';
      closed = false;
    }
    function endRow() {
      endCell();
      if (rows.length && row.length !== rows[0].length) {
        fail((rows.length + 1) + '. kaydın sütun sayısı başlıkla uyuşmuyor.');
      }
      rows.push(row);
      row = [];
    }
    for (let i = 0; i < s.length; i++) {
      const c = s[i];
      if (quoted) {
        if (c !== '"') cell += c;
        else if (s[i + 1] === '"') { cell += '"'; i++; }
        else { quoted = false; closed = true; }
      } else if (c === sep) endCell();
      else if (c === '\n' || c === '\r') {
        if (c === '\r' && s[i + 1] === '\n') i++;
        endRow();
      } else if (closed) fail('Kapanan tırnaktan sonra ayırıcı veya satır sonu bekleniyor.');
      else if (c === '"') {
        if (cell.length) fail('Alan içindeki çift tırnakları iki kez yaz ve alanı tırnak içine al.');
        quoted = true;
      } else cell += c;
    }
    if (quoted) fail('Kapanmamış çift tırnak var.');
    if (row.length || cell.length || closed) endRow();
    if (rows.length < 2) fail('Başlık ve en az bir veri satırı gir.');
    const header = rows[0];
    if (header.some(c => !c.trim()) || new Set(header).size !== header.length) {
      fail('Her sütuna boş olmayan, benzersiz bir başlık ver.');
    }
    return rows;
  }

  register({
    id: 'yaz-csv-json', name: 'CSV’den JSON’a', aliases: ['CSV JSON dönüştürücü', 'Tablodan JSON üret'],
    purpose: 'Başlıklı tabloyu JSON nesne dizisine çevirir. Girdi CSV|ayraç. Ayraç virgul, noktali veya sekme. Çok satırlı tabloyu metin alanına yapıştır.',
    fields: [area('metin', 'Başlıklı CSV', 'kod,şehir,not\n001,İzmir,"Kırmızı, mavi"\n002,Ankara,"Çok iyi"'), separator()],
    note: 'İlk satır sütun adlarını belirler. Başındaki sıfırlar ve boş hücreler dahil tüm değerler metin olarak kalır.',
    run(v) {
      const [header, ...rows] = csvRows(v.metin, delimiter(v.ayrac));
      const names = header.map(s => JSON.stringify(s));
      let result = '[\n';
      rows.forEach((row, index) => {
        if (index) result += ',\n';
        result += '  {' + row.map((s, i) => names[i] + ': ' + JSON.stringify(s)).join(', ') + '}';
        output(result);
      });
      return [['JSON dizisi', output(result + '\n]')], ['Veri satırı', fmt(rows.length, 0)]];
    }
  });

  register({
    id: 'yaz-json-csv', name: 'JSON’dan CSV’ye', aliases: ['JSON CSV dönüştürücü', 'JSON dizisini tabloya çevir'],
    purpose: 'Düz JSON nesnelerinden başlıklı CSV üretir. Girdi JSON|ayraç. Ayraç virgul, noktali veya sekme. Örnek [{"ad":"Ece","puan":42}]|virgul',
    fields: [area('metin', 'JSON nesne dizisi', '[{"ad":"Ece","puan":42},{"ad":"Ali","puan":39}]'), separator()],
    note: 'Eksik ve null alanlar boş kalır. Formül gibi başlayan metinlere tek tırnak eklenir. İç içe nesne ve diziler kabul edilmez.',
    run(v) {
      const sep = delimiter(v.ayrac), tokens = jsonTokens(v.metin);
      const columns = new Set(), rows = [];
      let escaped = 0;
      function quote(s) {
        // JSON escapes can decode to a lone surrogate even when the source
        // itself is well formed. Reject it before copying a broken CSV cell.
        if (s.length) read(s);
        if (/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f]/.test(s)) fail('CSV hücresinde desteklenmeyen kontrol karakteri var.');
        if (/^[\s\p{Cf}]*[=+@\-\t\r\n＝＋＠－]/u.test(s)) { s = "'" + s; escaped++; }
        return '"' + s.replace(/"/g, '""') + '"';
      }
      if (tokens[0] !== '[') fail('Dış düzeyde bir JSON dizisi bekleniyor.');
      let i = 1;
      while (tokens[i] !== ']') {
        if (tokens[i++] !== '{') fail('Dizinin her elemanı bir nesne olmalı.');
        const row = new Map();
        while (tokens[i] !== '}') {
          const column = JSON.parse(tokens[i]);
          if (!column.trim()) fail('Alan adı boş olamaz.');
          columns.add(column);
          if (columns.size > 128) fail('Tablo en fazla 128 sütun içerebilir.');
          const t = tokens[i + 2];
          if (t === '[' || t === '{') fail('İç içe nesne veya dizi bulundu. Önce her alanı tek değere indir.');
          row.set(column, t[0] === '"' ? quote(JSON.parse(t)) : t === 'null' ? '' : t);
          i += 3;
          if (tokens[i] === ',') i++;
        }
        rows.push(row);
        i++;
        if (tokens[i] === ',') i++;
      }
      if (!columns.size) fail('En az bir alan içeren bir nesne dizisi gir.');
      const names = Array.from(columns);
      let result = names.map(quote).join(sep);
      for (const row of rows) result = output(result + '\r\n' + names.map(name => row.get(name) || '').join(sep));
      return [['CSV', result], ['Veri satırı', fmt(rows.length, 0)], ['Korunan hücre', fmt(escaped, 0)]];
    }
  });

  register({
    id: 'yaz-url', name: 'URL Bileşeni Kodlayıcı', aliases: ['URL kodla', 'URL kodunu çöz'],
    purpose: 'Tek URL bileşenine yüzde kodlaması uygular veya kodlamayı çözer. Girdi metin|mod. Mod kodla veya coz. Örnek çay ve süt|kodla',
    fields: [area('metin', 'Metin veya kodlanmış bileşen', 'çay ve süt + limon'), mode()],
    note: 'Bağlantıyı açmaz. Boşluğu %20 olarak kodlar. Çözümde artı işareti aynen kalır.',
    run(v) {
      const s = read(v.metin);
      if (v.mod === 'kodla') {
        const encoded = encodeURIComponent(s).replace(/[!'()*]/g, c => '%' + c.charCodeAt(0).toString(16).toUpperCase());
        return [['Kodlanmış bileşen', output(encoded)]];
      }
      if (v.mod !== 'coz') fail('Kodla veya çöz seçeneğini kullan.');
      try { return [['Çözülmüş bileşen', decodeURIComponent(s)]]; }
      catch (_) { fail('Yüzde kodlaması veya UTF-8 dizisi geçersiz.'); }
    }
  });

  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  function pack(bytes) {
    let result = '';
    for (let i = 0; i < bytes.length; i += 3) {
      const x = (bytes[i] << 16) | (bytes[i + 1] << 8) | (bytes[i + 2] || 0);
      result += alphabet[x >>> 18] + alphabet[x >>> 12 & 63]
        + (i + 1 < bytes.length ? alphabet[x >>> 6 & 63] : '=')
        + (i + 2 < bytes.length ? alphabet[x & 63] : '=');
    }
    return result;
  }
  register({
    id: 'yaz-base64', name: 'UTF-8 Base64 Dönüştürücü', aliases: ['Base64 kodla', 'Base64 çöz'],
    purpose: 'UTF-8 metnini standart Base64 biçimine çevirir veya geri çözer. Girdi metin|mod. Mod kodla veya coz. Örnek Merhaba dünya|kodla',
    fields: [area('metin', 'Metin veya Base64', 'İzmir’den merhaba ☀'), mode()],
    note: 'Base64 şifreleme sağlamaz. Çözüm için standart alfabeyi ve gerekiyorsa sondaki eşittir işaretlerini kullan.',
    run(v) {
      const s = read(v.metin, v.mod === 'coz' ? 65536 : 16384);
      const bytes = [];
      if (v.mod === 'kodla') {
        const escaped = encodeURIComponent(s);
        for (let i = 0; i < escaped.length; i++) {
          if (escaped[i] === '%') { bytes.push(parseInt(escaped.slice(i + 1, i + 3), 16)); i += 2; }
          else bytes.push(escaped.charCodeAt(i));
        }
        return [['Base64', pack(bytes)], ['UTF-8 bayt', fmt(bytes.length, 0)]];
      }
      if (v.mod !== 'coz') fail('Kodla veya çöz seçeneğini kullan.');
      if (s.length % 4 || !/^[A-Za-z0-9+/]+={0,2}$/.test(s)) fail('Base64 alfabesini ve dolgu işaretlerini kontrol et.');
      let bits = 0, count = 0;
      for (const c of s) {
        if (c === '=') break;
        bits = (bits << 6) | alphabet.indexOf(c);
        count += 6;
        if (count >= 8) { count -= 8; bytes.push((bits >>> count) & 255); }
      }
      if (pack(bytes) !== s) fail('Base64 sonundaki dolgu bitleri geçersiz.');
      try {
        const decoded = decodeURIComponent(bytes.map(b => '%' + b.toString(16).padStart(2, '0')).join(''));
        return [['Çözülmüş metin', decoded], ['UTF-8 bayt', fmt(bytes.length, 0)]];
      } catch (_) { fail('Bu veri geçerli UTF-8 metni içermiyor.'); }
    }
  });

  register({
    id: 'yaz-unix', name: 'Unix Zaman Dönüştürücü', aliases: ['Unix zaman damgası', 'Epoch dönüştürücü'],
    purpose: 'Unix saniyesi, milisaniyesi ve UTC tarihi arasında dönüşüm yapar. Girdi değer|birim. Birim s, ms veya utc. Örnek 1704067200|s',
    fields: [text('deger', 'Zaman damgası veya UTC tarihi', '1704067200'),
      choice('birim', 'Giriş biçimi', [['s', 'Unix saniye'], ['ms', 'Unix milisaniye'], ['utc', 'UTC tarihi']])],
    note: 'UTC için 2024-01-01T00:00:00Z biçimini kullan. Saniyeden sonra üç basamaklı milisaniye ekleyebilirsin. Takvim aralığı 0001–9999.',
    run(v) {
      const s = read(v.deger, 32).trim();
      let ms;
      if (v.birim === 'utc') {
        if (!/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{3})?Z$/.test(s)) fail('UTC tarihini 2024-01-01T00:00:00Z biçiminde gir.');
        ms = Date.parse(s);
        if (!Number.isFinite(ms) || new Date(ms).toISOString() !== (s.includes('.') ? s : s.slice(0, -1) + '.000Z')) {
          fail('Takvim tarihini ve saat değerlerini kontrol et.');
        }
      } else if (v.birim === 's' || v.birim === 'ms') {
        if (!(v.birim === 's' ? /^-?\d+(?:[.,]\d{1,3})?$/ : /^-?\d+$/).test(s)) fail('Milisaniyeyi tam sayı, saniyeyi en fazla üç ondalık basamakla gir.');
        ms = Math.round(Number(s.replace(',', '.')) * (v.birim === 's' ? 1000 : 1));
      } else fail('Bir zaman birimi seç.');
      if (ms < -62135596800000 || ms > 253402300799999) fail('Tarih 0001–9999 aralığı dışında.');
      return [['UTC tarihi', new Date(ms).toISOString()], ['Unix saniye', String(ms / 1000)], ['Unix milisaniye', String(ms)]];
    }
  });

  register({
    id: 'yaz-taban', name: 'Sayı Tabanı Dönüştürücü', aliases: ['İkilik onluk dönüşüm', 'Hex dönüştürücü'],
    purpose: 'Tam sayıları 2 ile 36 arasındaki tabanlarda dönüştürür. Girdi sayı|kaynak taban|hedef taban. Örnek FF|16|10',
    fields: [text('sayi', 'Tam sayı', 'FF'), { key: 'kaynak', type: 'integer', label: 'Kaynak taban', example: '16' },
      { key: 'hedef', type: 'integer', label: 'Hedef taban', example: '10' }],
    note: 'En fazla 256 basamak gir. A–Z harfleri 10–35 değerlerini taşır. Negatif sayılar eksi işaretini korur.',
    run(v) {
      const from = v.kaynak, to = v.hedef;
      for (const base of [from, to]) if (!Number.isInteger(base) || base < 2 || base > 36) fail('Taban 2 ile 36 arasında tam sayı olmalı.');
      const literal = read(v.sayi, 260).trim();
      let digits = literal.replace(/^[+-]/, '');
      if (from === 16) digits = digits.replace(/^0x/i, '');
      if (from === 2) digits = digits.replace(/^0b/i, '');
      if (from === 8) digits = digits.replace(/^0o/i, '');
      if (!/^[a-zA-Z0-9]{1,256}$/.test(digits)) fail('1–256 basamaklı bir tam sayı gir.');
      let n = 0n;
      for (const c of digits.toUpperCase()) {
        const d = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'.indexOf(c);
        if (d >= from) fail('Bu sayı seçilen kaynak tabana uygun değil.');
        n = n * BigInt(from) + BigInt(d);
      }
      if (literal.startsWith('-')) n = -n;
      return [...new Set([to, 10, 2, 16, 8])].map(base => [base + ' tabanında', n.toString(base).toUpperCase()]);
    }
  });

  function asciiWords(value) {
    // Split before case folding to preserve boundaries in HTTPServer and ePosta.
    const words = read(value, 1024).normalize('NFKD').replace(/\p{M}+/gu, '').replace(/ı/g, 'i')
      .replace(/([A-Z]+)([A-Z][a-z])/g, '$1 $2').replace(/([a-z0-9])([A-Z])/g, '$1 $2')
      .toLowerCase().match(/[a-z0-9]+/g);
    if (!words) fail('Latin harfi veya rakam içeren bir metin gir.');
    return words;
  }
  register({
    id: 'yaz-slug', name: 'Türkçe Bağlantı Adı', aliases: ['Slug oluştur', 'URL dostu başlık'],
    purpose: 'Türkçe başlıktan kısa ve okunabilir bağlantı adı üretir. Girdi başlık|ayraç. Ayraç tire veya alt. Örnek Çığ ve Şehir|tire',
    fields: [text('metin', 'Başlık', 'İğneada’da Yaz Tatili 2026'),
      choice('ayrac', 'Sözcük ayırıcı', [['tire', 'Kısa çizgi'], ['alt', 'Alt çizgi']])],
    note: 'Türkçe harfleri Latin karşılıklarına çevirir. Noktalama işaretleri ve boşluklar tek ayırıcıya iner.',
    run(v) {
      if (!['tire', 'alt'].includes(v.ayrac)) fail('Bir sözcük ayırıcı seç.');
      const words = asciiWords(read(v.metin).replace(/['’]/g, ''));
      return [['Bağlantı adı', words.join(v.ayrac === 'tire' ? '-' : '_')]];
    }
  });

  register({
    id: 'yaz-isim', name: 'Değişken Adı Dönüştürücü', aliases: ['Camel case', 'Snake case'],
    purpose: 'Değişken veya sınıf adını farklı yazım biçimlerine çevirir. Girdi ad|biçim. Biçim camel, pascal, snake veya sabit. Örnek ürün fiyatı|camel',
    fields: [text('metin', 'Ad veya açıklama', 'HTTP yanıt kodu'),
      choice('bicim', 'Öncelikli biçim', [['camel', 'camelCase'], ['pascal', 'PascalCase'], ['snake', 'snake_case'], ['sabit', 'SABİT']])],
    note: 'Rakamla başlayan ada alt çizgi ekler. Kullandığın programlama dilinin ayrılmış sözcüklerini ayrıca kontrol et.',
    run(v) {
      const words = asciiWords(v.metin);
      const upper = s => s[0].toUpperCase() + s.slice(1);
      const prefix = /^\d/.test(words[0]) ? '_' : '';
      const forms = new Map([
        ['camel', ['camelCase', words[0] + words.slice(1).map(upper).join('')]],
        ['pascal', ['PascalCase', words.map(upper).join('')]],
        ['snake', ['snake_case', words.join('_')]],
        ['sabit', ['UPPER_SNAKE_CASE', words.join('_').toUpperCase()]]
      ]);
      if (!forms.has(v.bicim)) fail('Bir yazım biçimi seç.');
      return [...new Set([v.bicim, ...forms.keys()])].map(id => [forms.get(id)[0], prefix + forms.get(id)[1]]);
    }
  });

  const lines = s => read(s).replace(/\r\n?/g, '\n').split('\n');
  register({
    id: 'yaz-fark', name: 'Satır Karşılaştırma', aliases: ['Metin farkı', 'Satır diff'],
    purpose: 'İki metnin eklenen ve silinen satırlarını sıra ve tekrarları koruyarak gösterir. Girdi eski metin|yeni metin. Örnek Sürüm 1|Sürüm 2',
    fields: [area('eski', 'Önceki metin', 'başla\nmavi\nyeşil\nbitir'),
      area('yeni', 'Yeni metin', 'başla\nlacivert\nyeşil\nmor\nbitir')],
    note: 'Eksi eski metindeki, artı yeni metindeki satır numarasını gösterir. Boşluklar önemlidir. Her metin en fazla 1.000 satır olabilir.',
    run(v) {
      const a = lines(v.eski), b = lines(v.yeni), m = a.length, n = b.length;
      if (m > 1000 || n > 1000) fail('Karşılaştırma için her metinde en fazla 1.000 satır kullan.');
      // Longest common subsequence. The bounded grid uses under 2 MiB.
      const d = Array.from({ length: m + 1 }, () => new Uint16Array(n + 1));
      for (let i = m - 1; i >= 0; i--) {
        for (let j = n - 1; j >= 0; j--) {
          d[i][j] = a[i] === b[j] ? 1 + d[i + 1][j + 1] : Math.max(d[i + 1][j], d[i][j + 1]);
        }
      }
      const changes = [];
      let i = 0, j = 0;
      while (i < m || j < n) {
        if (i < m && j < n && a[i] === b[j]) { i++; j++; }
        else if (j >= n || (i < m && d[i + 1][j] >= d[i][j + 1])) {
          changes.push('− ' + (i + 1) + ' │ ' + (a[i] || '⟨boş satır⟩')); i++;
        } else {
          changes.push('+ ' + (j + 1) + ' │ ' + (b[j] || '⟨boş satır⟩')); j++;
        }
      }
      return [['Değişiklikler', changes.join('\n') || 'İki metin aynı.'],
        ['Eklenen satır', fmt(n - d[0][0], 0)], ['Silinen satır', fmt(m - d[0][0], 0)]];
    }
  });

  register({
    id: 'yaz-satir', name: 'Satırları Tekilleştir ve Sırala', aliases: ['Tekrarlı satırları sil', 'Listeyi sırala'],
    purpose: 'Yinelenen satırları kaldırır ve isteğe göre Türkçe sıralar. Girdi liste|mod. Mod koru, artan veya azalan. Listeyi satır satır yapıştır.',
    fields: [area('metin', 'Her satıra bir öğe', 'Şeftali\nArmut\nİncir\nArmut\nÇilek'),
      choice('mod', 'Sıralama', [['artan', 'A’dan Z’ye'], ['azalan', 'Z’den A’ya'], ['koru', 'İlk görülme sırası']])],
    note: 'Yalnızca bire bir aynı satırlar birleşir. Harf büyüklüğü, boşluklar ve varsa en sondaki satır sonu korunur.',
    run(v) {
      if (!['koru', 'artan', 'azalan'].includes(v.mod)) fail('Bir sıralama seç.');
      const all = lines(v.metin), final = all[all.length - 1] === '';
      if (final) all.pop();
      const unique = Array.from(new Set(all));
      if (v.mod !== 'koru') {
        const order = new Intl.Collator('tr-TR', { numeric: true });
        unique.sort((a, b) => v.mod === 'artan' ? order.compare(a, b) : order.compare(b, a));
      }
      return [['Tekil satırlar', unique.join('\n') + (final ? '\n' : '')],
        ['Kaldırılan tekrar', fmt(all.length - unique.length, 0)], ['Kalan satır', fmt(unique.length, 0)]];
    }
  });

  register({
    id: 'yaz-harf', name: 'Türkçe Harf Dönüşümü', aliases: ['Büyük küçük harf', 'Baş harfleri büyüt'],
    purpose: 'Türkçe i, İ, ı ve I kurallarına göre harf büyüklüğünü değiştirir. Girdi metin|mod. Mod buyuk, kucuk veya baslik. Örnek İzmir ışıkları|buyuk',
    fields: [area('metin', 'Metin', 'ışıklar içinde İzmir'),
      choice('mod', 'Yazım', [['buyuk', 'BÜYÜK HARF'], ['kucuk', 'küçük harf'], ['baslik', 'Baş Harfler Büyük']])],
    note: 'Başlık biçiminde her sözcüğün ilk harfi büyür. Kesme işaretinden sonra gelen ekler küçük kalır.',
    run(v) {
      const s = read(v.metin), lower = s.toLocaleLowerCase('tr-TR');
      if (v.mod === 'buyuk') return [['Büyük harf', s.toLocaleUpperCase('tr-TR')]];
      if (v.mod === 'kucuk') return [['Küçük harf', lower]];
      if (v.mod !== 'baslik') fail('Bir yazım biçimi seç.');
      return [['Başlık biçimi', lower.replace(/(^|[^\p{L}\p{M}'’])(\p{L})/gu, (_, space, c) => space + c.toLocaleUpperCase('tr-TR'))]];
    }
  });

  register({
    id: 'yaz-siklik', name: 'Kelime Sıklığı', aliases: ['En sık kelimeler', 'Sözcük frekansı'],
    purpose: 'Metinde en çok geçen sözcükleri tekrar sayılarıyla sıralar. Girdi metin|sonuç sayısı. Örnek bir elma bir armut iki elma|3',
    fields: [area('metin', 'Metin', 'Bir elma, bir armut. İki elma, bir kiraz.'),
      { key: 'adet', type: 'integer', min: 1, max: 50, label: 'Gösterilecek sözcük sayısı', example: '5' }],
    note: 'Türkçe küçük harfe göre gruplar. Tek başına sayıları saymaz. Eşit sıklıktaki sözcükleri alfabetik sıralar.',
    run(v) {
      if (!Number.isInteger(v.adet) || v.adet < 1 || v.adet > 50) fail('Sonuç sayısı 1 ile 50 arasında olmalı.');
      const words = read(v.metin).normalize('NFC').toLocaleLowerCase('tr-TR').replace(/’/g, "'")
        .match(/\p{L}[\p{L}\p{M}]*(?:'\p{L}[\p{L}\p{M}]*)*/gu);
      if (!words) fail('Metinde sayılabilecek bir sözcük bulunamadı.');
      const counts = new Map();
      for (const word of words) counts.set(word, (counts.get(word) || 0) + 1);
      const order = new Intl.Collator('tr-TR');
      const top = Array.from(counts).sort((a, b) => b[1] - a[1] || order.compare(a[0], b[0])).slice(0, v.adet);
      return [['Sözcük ve tekrar sayısı', top.map(([word, n]) => word + ' · ' + fmt(n, 0)).join('\n')],
        ['Farklı sözcük', fmt(counts.size, 0)]];
    }
  });

  register({
    id: 'yaz-degistir', name: 'Düz Metinde Bul ve Değiştir', aliases: ['Metin değiştir', 'Toplu sözcük değiştir'],
    purpose: 'Harf büyüklüğünü gözeterek eşleşen tüm metinleri değiştirir. Girdi metin|aranan|yeni metin. Örnek mavi ve mavi|mavi|yeşil',
    fields: [area('metin', 'Kaynak metin', 'Sürüm 1.0\nBelge 1.0'), text('aranan', 'Aranan', '1.0'), text('yeni', 'Yeni metin', '1.1')],
    note: 'Eşleşmeler üst üste binmez. Nokta, yıldız ve dolar işaretleri dahil her karakter aynen kullanılır.',
    run(v) {
      const parts = read(v.metin).split(read(v.aranan, 1024)), value = read(v.yeni, 1024);
      const count = parts.length - 1;
      if (v.metin.length + count * (value.length - v.aranan.length) > 65536) fail('Sonuç çok uzun. Değiştirme metnini kısalt.');
      return [['Yeni metin', parts.join(value)], ['Değiştirilen eşleşme', fmt(count, 0)]];
    }
  });

  register({
    id: 'yaz-unicode', name: 'Unicode Kod Noktaları', aliases: ['Unicode çöz', 'Karakter kodu bul'],
    purpose: 'Metni U+ kod noktalarına dönüştürür veya kodlardan metin üretir. Girdi metin|mod. Mod kodla veya coz. Örnek U+0130 U+007A|coz',
    fields: [area('metin', 'Metin veya boşlukla ayrılmış U+ kodları', 'İzmir 🌊'), mode()],
    note: 'Bir emoji birden çok kod noktasından oluşabilir. Metne dönüşümde geçersiz ve ayrılmış vekil kodlar reddedilir.',
    run(v) {
      const s = read(v.metin);
      if (v.mod === 'kodla') {
        const codes = Array.from(s, c => 'U+' + c.codePointAt(0).toString(16).toUpperCase().padStart(4, '0'));
        return [['Kod noktaları', output(codes.join(' '))], ['Kod noktası sayısı', fmt(codes.length, 0)]];
      }
      if (v.mod !== 'coz') fail('Kodla veya çöz seçeneğini kullan.');
      const chars = s.trim().split(/\s+/).map(code => {
        if (!/^U\+[0-9a-f]{4,6}$/i.test(code)) fail('Her kodu U+0130 biçiminde yaz. Kodları boşlukla ayır.');
        const n = parseInt(code.slice(2), 16);
        if (n > 0x10FFFF || (n >= 0xD800 && n <= 0xDFFF)) fail('Geçersiz Unicode kod noktası.');
        return String.fromCodePoint(n);
      });
      return [['Metin', chars.join('')], ['Kod noktası sayısı', fmt(chars.length, 0)]];
    }
  });

  register({
    id: 'yaz-girinti', name: 'Kod Girintisi Düzenleyici', aliases: ['Sekmeyi boşluğa çevir', 'Girinti dönüştür'],
    purpose: 'Satır başlarındaki sekme ve boşlukları aynı görsel genişlikte dönüştürür. Girdi kod|hedef|sekme genişliği. Hedef bosluk veya sekme. Genişlik 1–8.',
    fields: [area('metin', 'Kaynak metin', 'gövde\n\tbirinci\n\t\tikinci'),
      choice('hedef', 'Yeni girinti', [['bosluk', 'Boşluk'], ['sekme', 'Sekme']]),
      { key: 'genislik', type: 'integer', min: 1, max: 8, label: 'Sekme genişliği', example: '4' }],
    note: 'Satır içlerine dokunmaz. Dil kurallarını incelemez. Python ve Makefile gibi girintiye duyarlı dosyalarda sonucu kontrol et.',
    run(v) {
      const width = v.genislik;
      if (!Number.isInteger(width) || width < 1 || width > 8) fail('Sekme genişliği 1 ile 8 arasında olmalı.');
      if (!['bosluk', 'sekme'].includes(v.hedef)) fail('Bir girinti biçimi seç.');
      let count = 0;
      const result = read(v.metin).replace(/^[ \t]+/gm, prefix => {
        let col = 0;
        for (const c of prefix) col += c === '\t' ? width - col % width : 1;
        const next = v.hedef === 'bosluk' ? ' '.repeat(col) : '\t'.repeat(Math.floor(col / width)) + ' '.repeat(col % width);
        if (next !== prefix) count++;
        return next;
      });
      return [['Girintili metin', output(result)], ['Değişen satır', fmt(count, 0)]];
    }
  });
})();
