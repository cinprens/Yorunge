(() => {
  'use strict';

  function number(key, label, example, min = 0, max = 1e9) {
    return {key, label, type: 'number', example, min, max};
  }
  function integer(key, label, example, min, max) {
    return {...number(key, label, example, min, max), type: 'integer'};
  }
  function choice(key, label, example, options) {
    return {key, label, type: 'select', example, options};
  }
  function daily(tool) {
    register({...tool, run(v) {
      for (const f of tool.fields) {
        const x = v[f.key];
        if (f.type === 'number' || f.type === 'integer') {
          if (!Number.isFinite(x) || x < f.min || x > f.max || (f.type === 'integer' && !Number.isInteger(x))) {
            throw new Error(f.label + ' alanındaki değeri kontrol et.');
          }
        } else if (typeof x !== 'string' || !x.trim() || (f.options && !f.options.some(([code]) => code === x))) {
          throw new Error(f.label + ' alanını kontrol et.');
        }
      }
      return tool.run(v);
    }});
  }

  function display(n, digits = 6) {
    if (!Number.isFinite(n)) throw new Error('Sonuç sayı sınırını aştı.');
    if (n !== 0 && (Math.abs(n) < 10 ** -digits || Math.abs(n) >= 1e15)) {
      return n.toExponential(6).replace('.', ',');
    }
    return fmt(n === 0 ? 0 : n, digits);
  }
  // Keep currency in kuruş and percentages in hundredths of one percent.
  function hundredths(x) {
    const units = Math.round(x * 100);
    if (units / 100 !== x) throw new Error('Tutar ve oran için en fazla iki ondalık basamak kullan.');
    return units;
  }
  const money = cents => fmt(cents / 100, 2) + ' TL';
  function decimal(token) {
    if (!/^[+-]?(?:\d+(?:[.,]\d+)?|[.,]\d+)$/.test(token)) {
      throw new Error('Sayıları binlik ayırıcı olmadan yaz. Ondalık için virgül veya nokta kullan.');
    }
    const value = Number(token.replace(',', '.'));
    if (!Number.isFinite(value) || Math.abs(value) > 1e12 || (value === 0 && /[1-9]/.test(token))) {
      throw new Error('Listedeki sayılardan biri desteklenen aralığın dışında.');
    }
    return value;
  }
  function numbers(text, limit) {
    const parts = text.trim().split(/[\s;]+/);
    if (parts.length > limit) throw new Error('En fazla ' + limit + ' sayı girebilirsin.');
    return parts.map(decimal);
  }

  daily({
    id: 'gun-kdv', name: 'KDV Hesabı', aliases: ['KDV', 'KDV dahil', 'KDV hariç', 'KDV ayır'],
    purpose: 'Verilen oranla KDV ekler veya dahil tutardan KDV ayırır. Girdi tutar|oran. Örnek 1500|12,5',
    fields: [number('tutar', 'Tutar (TL)', '1500'), number('oran', 'KDV oranı (%)', '12.5', 0, 100)],
    note: 'Tutarı KDV hariç aldıysan ilk iki satırı, KDV dahil aldıysan son iki satırı kullan.',
    run(v) {
      const amount = hundredths(v.tutar), rate = hundredths(v.oran);
      const added = Math.round(amount * rate / 10000);
      const base = Math.round(amount * 10000 / (10000 + rate));
      return [['KDV eklenmiş toplam', money(amount + added)], ['Eklenen KDV', money(added)],
              ['KDV çıkarılmış tutar', money(base)], ['Toplamın içindeki KDV', money(amount - base)]];
    }
  });

  daily({
    id: 'gun-indirim', name: 'İndirim Zinciri', aliases: ['Ardışık indirim', 'Sepet indirimi'],
    purpose: 'Peş peşe indirimlerin son fiyatını ve toplam tasarrufu bulur. Girdi fiyat|boşlukla ayrılmış oranlar. Örnek 1200|20 10 5',
    fields: [number('fiyat', 'İlk fiyat (TL)', '1200', 0.01),
             {key: 'oranlar', type: 'text', label: 'İndirimler (%)', example: '20 10 5'}],
    note: 'Oranları boşlukla ayır. Her indirim kalan fiyata uygulanır ve sonuç kuruşa yuvarlanır.',
    run(v) {
      const original = hundredths(v.fiyat), steps = [];
      let price = original;
      for (const rate of numbers(v.oranlar, 12)) {
        if (rate < 0 || rate > 100) throw new Error('Her indirim oranı 0 ile 100 arasında olmalı.');
        price = Math.round(price * (10000 - hundredths(rate)) / 10000);
        steps.push(['%' + fmt(rate, 2) + ' indirim sonrası', money(price)]);
      }
      return [['Son fiyat', money(price)], ['Tasarruf', money(original - price)],
              ['Toplam indirim', '%' + fmt((original - price) * 100 / original, 4)], ...steps.slice(0, -1)];
    }
  });

  daily({
    id: 'gun-yuzde', name: 'Bir Sayının Yüzdesi', aliases: ['Yüzde bul', 'Yüzde artır ve azalt'],
    purpose: 'Bir sayının verilen yüzdesini, eklenmiş ve çıkarılmış değerleri bulur. Girdi sayı|yüzde. Örnek 840|7,5',
    fields: [number('sayi', 'Sayı', '840', -1e12, 1e12), number('oran', 'Oran (%)', '7.5', 0, 10000)],
    note: 'Oranı yüzde olarak yaz. Örneğin yarısını bulmak için 50 gir.',
    run(v) {
      const part = v.sayi * v.oran / 100;
      return [['Yüzde karşılığı', display(part)], ['Eklenince', display(v.sayi + part)],
              ['Çıkarılınca', display(v.sayi * (100 - v.oran) / 100)]];
    }
  });

  daily({
    id: 'gun-degisim', name: 'Yüzde Değişim', aliases: ['Artış oranı', 'Azalış oranı', 'İki değer arasındaki fark'],
    purpose: 'İki değer arasındaki farkı, artışı veya düşüşü başlangıca göre hesaplar. Girdi eski değer|yeni değer. Örnek 480|540',
    fields: [number('ilk', 'Eski değer', '480'), number('son', 'Yeni değer', '540')],
    note: 'Başlangıç değeri sıfırsa yüzde değişim tanımsızdır.',
    run(v) {
      const diff = v.son - v.ilk;
      return [['Değişim', diff > 0 ? 'Artış' : diff < 0 ? 'Azalış' : 'Değişmedi'],
              ['Fark', display(diff)], ['Oran', v.ilk ? '%' + display(100 * diff / v.ilk, 4) : 'Tanımsız']];
    }
  });

  daily({
    id: 'gun-oranti', name: 'Doğru ve Ters Orantı', aliases: ['Oran orantı', 'İçler dışlar çarpımı'],
    purpose: 'İlk miktar ve karşılığından yeni karşılığı hesaplar. Girdi ilk miktar|ilk karşılık|yeni miktar|dogru veya ters. Örnek 4|300|6|dogru',
    fields: [number('ilk', 'İlk miktar', '4', 1e-9), number('deger', 'İlk karşılık', '300'),
             number('yeni', 'Yeni miktar', '6', 1e-9),
             choice('tur', 'İlişki', 'dogru', [['dogru', 'Doğru orantı'], ['ters', 'Ters orantı']])],
    note: 'Miktar iki katına çıktığında karşılık da iki katına çıkıyorsa doğru, yarıya iniyorsa ters orantıyı seç.',
    run(v) {
      const factor = v.tur === 'dogru' ? v.yeni / v.ilk : v.ilk / v.yeni;
      return [['Yeni karşılık', display(v.deger * factor)], ['Uygulanan çarpan', display(factor)]];
    }
  });

  daily({
    id: 'gun-paylas', name: 'Hesabı Paylaş', aliases: ['Adisyon böl', 'Kişi başı ödeme', 'Bahşiş hesapla'],
    purpose: 'Adisyonu istenen bahşişle kişi sayısına böler, artan kuruşları dağıtır. Girdi tutar|kişi|bahşiş yüzdesi. Örnek 428,50|3|8',
    fields: [number('tutar', 'Hesap (TL)', '428.50'), integer('kisi', 'Kişi sayısı', '3', 1, 10000),
             number('bahsis', 'Bahşiş (%)', '8', 0, 100)],
    note: 'Bahşiş yoksa 0 gir. Paylar arasında en fazla bir kuruş fark olur.',
    run(v) {
      const amount = hundredths(v.tutar), tip = Math.round(amount * hundredths(v.bahsis) / 10000);
      const total = amount + tip, extra = total % v.kisi, share = Math.floor(total / v.kisi);
      const rows = [['Toplam', money(total)], ['Bahşiş', money(tip)]];
      if (extra === 0) rows.push(['Kişi başı', money(share)]);
      else rows.push(['Kişi başı (' + extra + ' kişi)', money(share + 1)],
                     ['Kişi başı (' + (v.kisi - extra) + ' kişi)', money(share)]);
      return rows;
    }
  });

  daily({
    id: 'gun-tarif', name: 'Tarifi Ölçekle', aliases: ['Porsiyon değiştir', 'Malzeme miktarları'],
    purpose: 'Yemek tarifini yeni porsiyon sayısına uyarlar. Girdi ilk porsiyon|yeni porsiyon|noktalı virgülle ayrılan malzemeler. Örnek 4|6|250 g un; 2 yumurta; 1/2 bardak süt',
    fields: [number('ilk', 'Tarifteki porsiyon', '4', 0.01, 10000), number('yeni', 'Yeni porsiyon', '6', 0.01, 10000),
             {key: 'liste', type: 'textarea', label: 'Malzemeler', example: '250 g un; 2 yumurta; 1/2 bardak süt'}],
    note: 'Önce miktarı yaz. Malzemeleri satır sonu veya noktalı virgülle ayır. Kesirli adetleri gerektiğinde kendin yuvarla.',
    run(v) {
      const list = v.liste.split(/[;\n]/).map(line => line.trim()).filter(Boolean);
      if (!list.length || list.length > 30) throw new Error('1 ile 30 arasında malzeme yaz.');
      const scale = v.yeni / v.ilk;
      const rows = list.map((line, i) => {
        const match = /^(?:(?:(\d+)\s+)?(\d+)\/(\d+)|(\d+(?:[.,]\d+)?))\s+(.+)$/.exec(line);
        if (!match || match[5].length > 100 || !/\p{L}/u.test(match[5])) {
          throw new Error((i + 1) + '. malzemeyi miktarıyla birlikte yaz. Örnek 250 g un');
        }
        const [, whole, numerator, denominator, value, name] = match;
        const divisor = denominator ? decimal(denominator) : 1;
        if (!divisor) throw new Error('Kesrin paydası sıfır olamaz.');
        const amount = value ? decimal(value) : decimal(whole || '0') + decimal(numerator) / divisor;
        if (amount <= 0) throw new Error('Malzeme miktarı pozitif olmalı.');
        return [(i + 1) + '. malzeme', display(amount * scale, 4) + ' ' + name];
      });
      return [['Ölçek', display(scale) + ' kat'], ...rows];
    }
  });

  daily({
    id: 'gun-yakit', name: 'Yolculuk Yakıt Gideri', aliases: ['Yakıt maliyeti', 'Benzin masrafı'],
    purpose: 'Yol mesafesi, tüketim ve litre fiyatıyla yakıt ihtiyacını ve masrafı bulur. Girdi km|100 km başına litre|litre fiyatı. Örnek 320|6,5|45',
    fields: [number('km', 'Mesafe (km)', '320', 0, 1e6), number('tuketim', 'Tüketim (L/100 km)', '6.5', 0, 1000),
             number('fiyat', 'Litre fiyatı (TL)', '45', 0, 1e5)],
    note: 'Gidiş dönüş için toplam mesafeyi gir. Tüketimin sabit kaldığı varsayılır.',
    run(v) {
      const litres = v.km * v.tuketim / 100;
      return [['Yakıt gideri', fmt(litres * v.fiyat, 2) + ' TL'], ['Yakıt ihtiyacı', display(litres, 3) + ' L'],
              ['Kilometre başına', display(v.tuketim * v.fiyat / 100, 4) + ' TL']];
    }
  });

  daily({
    id: 'gun-istatistik', name: 'Sayıların Özeti', aliases: ['İstatistik hesapla', 'Ortalama ve medyan', 'Standart sapma'],
    purpose: 'Sayı listesinin toplamını, ortalamasını, medyanını ve standart sapmasını hesaplar. Girdi boşlukla ayrılan sayılar. Örnek 8 10,5 11 13',
    fields: [{key: 'liste', type: 'textarea', label: 'Sayılar', example: '8 10,5 11 13'}],
    note: 'Sayıları boşluk, noktalı virgül veya satır sonuyla ayır. Virgül ondalık içindir. Standart sapma tüm liste için hesaplanır.',
    run(v) {
      const data = numbers(v.liste, 5000).sort((a, b) => a - b), n = data.length;
      let sum = 0, correction = 0;
      for (const x of data) {
        const next = sum + x;
        correction += Math.abs(sum) >= Math.abs(x) ? (sum - next) + x : (x - next) + sum;
        sum = next;
      }
      sum += correction;
      const mean = sum / n;
      const median = (data[Math.floor((n - 1) / 2)] + data[Math.floor(n / 2)]) / 2;
      // Shift before averaging to keep tiny spreads around a large value.
      const offset = data.reduce((total, x) => total + (x - median), 0) / n;
      const sd = Math.sqrt(data.reduce((total, x) => total + (x - median - offset) ** 2, 0) / n);
      return [['Ortalama', display(mean)], ['Medyan', display(median)], ['Toplam', display(sum)],
              ['En küçük', display(data[0])], ['En büyük', display(data[n - 1])],
              ['Standart sapma', display(sd)], ['Sayı adedi', fmt(n)]];
    }
  });

  // Calendar calculations use UTC midnight so clock changes never shorten a day.
  const day = 86400000;
  const weekdays = ['Pazar', 'Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi'];
  function calendar(text) {
    if (!/^[1-9]\d{3}-\d{2}-\d{2}$/.test(text)) throw new Error('Tarihi yıl-ay-gün biçiminde yaz. Örnek 2024-02-29');
    const [y, m, d] = text.split('-').map(Number);
    const date = new Date(Date.UTC(y, m - 1, d));
    if (date.getUTCFullYear() !== y || date.getUTCMonth() !== m - 1 || date.getUTCDate() !== d) {
      throw new Error('Takvimde böyle bir gün yok.');
    }
    return date;
  }
  function ordered(v) {
    const start = calendar(v.ilk), end = calendar(v.son);
    if (end < start) throw new Error('İkinci tarih ilk tarihten önce olamaz.');
    return [start, end];
  }
  daily({
    id: 'gun-tarih-farki', name: 'İki Tarih Arası', aliases: ['Gün farkı', 'Tarih farkı', 'Hafta içi gün sayısı'],
    purpose: 'İki tarih arasındaki günleri, haftaları ve hafta içlerini sayar. Girdi başlangıç|bitiş (YYYY-AA-GG). Örnek 2024-02-26|2024-03-03',
    fields: [{key: 'ilk', type: 'date', label: 'Başlangıç', example: '2024-02-26'},
             {key: 'son', type: 'date', label: 'Bitiş', example: '2024-03-03'}],
    note: 'Hafta içi sayımına iki tarih de dahildir. Resmî tatiller çıkarılmaz.',
    run(v) {
      const [a, b] = ordered(v), days = (b - a) / day;
      let weekdays = Math.floor((days + 1) / 7) * 5;
      for (let i = 0; i < (days + 1) % 7; i++) {
        if ((a.getUTCDay() + i + 6) % 7 < 5) weekdays++;
      }
      return [['Geçen gün', fmt(days)], ['Geçen süre', fmt(Math.floor(days / 7)) + ' hafta ' + days % 7 + ' gün'],
              ['İki tarih dahil', fmt(days + 1) + ' gün'], ['Hafta içi', fmt(weekdays) + ' gün']];
    }
  });

  daily({
    id: 'gun-yas', name: 'Yaş Hesabı', aliases: ['Yaşımı hesapla', 'Doğum tarihinden yaş'],
    purpose: 'Belirli bir tarihteki yaşı yıl, ay ve gün olarak hesaplar. Girdi doğum tarihi|hesap tarihi (YYYY-AA-GG). Örnek 2000-02-29|2025-03-12',
    fields: [{key: 'ilk', type: 'date', label: 'Doğum tarihi', example: '2000-02-29'},
             {key: 'son', type: 'date', label: 'Yaşın hesaplanacağı tarih', example: '2025-03-12'}],
    note: 'Doğum günü ilgili ayda yoksa ayın son günü kullanılır. Örneğin 29 Şubat yerine o yılın 28 Şubat günü alınır.',
    run(v) {
      const [a, b] = ordered(v);
      const anniversary = n => {
        const month = a.getUTCMonth() + n, year = a.getUTCFullYear();
        const last = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
        return new Date(Date.UTC(year, month, Math.min(last, a.getUTCDate())));
      };
      let months = (b.getUTCFullYear() - a.getUTCFullYear()) * 12 + b.getUTCMonth() - a.getUTCMonth();
      if (anniversary(months) > b) months--;
      const days = (b - anniversary(months)) / day;
      return [['Yaş', Math.floor(months / 12) + ' yıl ' + months % 12 + ' ay ' + days + ' gün'],
              ['Tamamlanan ay', fmt(months)], ['Geçen gün', fmt((b - a) / day)]];
    }
  });

  daily({
    id: 'gun-tarih-ekle', name: 'Tarihe Gün Ekle', aliases: ['Tarihten gün çıkar', 'Hangi güne denk gelir'],
    purpose: 'Bir tarihten belirtilen gün kadar ileri veya geri gider. Girdi tarih (YYYY-AA-GG)|işaretli gün sayısı. Örnek 2024-03-01|-1',
    fields: [{key: 'tarih', type: 'date', label: 'Başlangıç tarihi', example: '2024-03-01'},
             integer('gun', 'Eklenecek gün', '-1', -3300000, 3300000)],
    note: 'Geri gitmek için eksi işareti kullan. Başlangıç tarihi sıfırıncı gündür.',
    run(v) {
      const result = new Date(calendar(v.tarih).getTime() + v.gun * day);
      if (result.getUTCFullYear() < 1000 || result.getUTCFullYear() > 9999) {
        throw new Error('Sonuç 1000 ile 9999 yılları arasında olmalı.');
      }
      return [['Tarih', result.toISOString().slice(0, 10).split('-').reverse().join('.')],
              ['Gün', weekdays[result.getUTCDay()]]];
    }
  });

  daily({
    id: 'gun-sure', name: 'Saat Farkı', aliases: ['Geçen süre', 'İki saat arası'],
    purpose: 'İki saat arasındaki süreyi gece yarısını da dikkate alarak hesaplar. Girdi başlangıç|bitiş (SS:DD). Örnek 22:45|01:15',
    fields: [{key: 'ilk', type: 'time', label: 'Başlangıç', example: '22:45'},
             {key: 'son', type: 'time', label: 'Bitiş', example: '01:15'}],
    note: 'Bitiş daha erkense ertesi gün kabul edilir. Eşit saatler sıfır süre verir.',
    run(v) {
      const minutes = text => {
        if (!/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(text)) throw new Error('Saati 24 saat biçiminde yaz. Örnek 08:30');
        return Number(text.slice(0, 2)) * 60 + Number(text.slice(3));
      };
      const start = minutes(v.ilk), end = minutes(v.son), elapsed = (end - start + 1440) % 1440;
      return [['Süre', Math.floor(elapsed / 60) + ' saat ' + elapsed % 60 + ' dakika'],
              ['Dakika', fmt(elapsed)], ['Ondalık saat', fmt(elapsed / 60)], ['Bitiş', end < start ? 'Ertesi gün' : 'Aynı gün']];
    }
  });

  function converter({id, name, aliases, units, example, note, convert, min = 0}) {
    const options = units.map(([key, label]) => [key, label]);
    daily({
      id, name, aliases, note,
      purpose: name + ' ile iki birim arasında çeviri yapar. Girdi değer|kaynak birim|hedef birim. Birimler ' +
        units.map(([key]) => key).join(', ') + '. Örnek ' + example.join('|'),
      fields: [number('deger', 'Değer', example[0], min, 1e12), choice('kaynak', 'Kaynak birim', example[1], options),
               choice('hedef', 'Hedef birim', example[2], options)],
      run(v) {
        const source = units.find(([key]) => key === v.kaynak);
        const target = units.find(([key]) => key === v.hedef);
        const value = convert ? convert(v) : v.deger * (source[2] / target[2]);
        const symbol = unit => unit[1].startsWith('°') || unit[0] === 'k' ? unit[1] :
          ({ml: 'mL', cl: 'cL', dl: 'dL', l: 'L', cm3: 'cm³', m3: 'm³', gal: 'ABD galonu'})[unit[0]] || unit[0];
        return [['Sonuç', display(value, 9) + ' ' + symbol(target)], ['Başlangıç', display(v.deger, 9) + ' ' + symbol(source)]];
      }
    });
  }
  converter({
    id: 'gun-uzunluk', name: 'Uzunluk Dönüştürücü', aliases: ['Mesafe çevir', 'İnç santimetre'],
    units: [['mm', 'Milimetre', 0.001], ['cm', 'Santimetre', 0.01], ['m', 'Metre', 1], ['km', 'Kilometre', 1000],
            ['in', 'İnç', 0.0254], ['ft', 'Fit', 0.3048], ['yd', 'Yarda', 0.9144], ['mi', 'Mil', 1609.344]],
    example: ['27', 'in', 'cm'], note: 'Mil seçeneği kara milini ifade eder.'
  });
  converter({
    id: 'gun-kutle', name: 'Kütle Dönüştürücü', aliases: ['Ağırlık çevir', 'Gram kilogram'],
    units: [['mg', 'Miligram', 0.001], ['g', 'Gram', 1], ['kg', 'Kilogram', 1000], ['t', 'Ton', 1000000],
            ['oz', 'Ons', 28.349523125], ['lb', 'Libre', 453.59237]],
    example: ['2.5', 'lb', 'kg'], note: 'Ons, günlük ağırlık ölçüsüdür. Kıymetli madenlerde kullanılan troy ons farklıdır.'
  });
  converter({
    id: 'gun-hacim', name: 'Hacim Dönüştürücü', aliases: ['Litre çevir', 'Sıvı ölçüleri'],
    units: [['ml', 'Mililitre', 0.001], ['cl', 'Santilitre', 0.01], ['dl', 'Desilitre', 0.1],
            ['l', 'Litre', 1], ['cm3', 'Santimetreküp', 0.001], ['m3', 'Metreküp', 1000], ['gal', 'ABD galonu', 3.785411784]],
    example: ['1.5', 'l', 'ml'], note: 'Galon için ABD sıvı galonu kullanılır.'
  });
  converter({
    id: 'gun-sicaklik', name: 'Sıcaklık Dönüştürücü', aliases: ['Derece çevir', 'Fahrenheit Celsius'],
    units: [['c', '°C'], ['f', '°F'], ['k', 'K']], min: -459.67,
    example: ['68', 'f', 'c'], note: 'Sıcaklık değerini gir. Mutlak sıfırın altındaki değerler kabul edilmez.',
    convert(v) {
      const zero = {c: -273.15, f: -459.67, k: 0};
      if (v.deger < zero[v.kaynak]) throw new Error('Sıcaklık mutlak sıfırdan düşük olamaz.');
      if (v.kaynak === v.hedef) return v.deger;
      if (v.deger === zero[v.kaynak]) return zero[v.hedef];
      const c = v.kaynak === 'f' ? (v.deger - 32) * 5 / 9 : v.kaynak === 'k' ? v.deger - 273.15 : v.deger;
      return v.hedef === 'f' ? c * 9 / 5 + 32 : v.hedef === 'k' ? c + 273.15 : c;
    }
  });

  daily({
    id: 'gun-kaplama', name: 'Zemin Kaplama Hesabı', aliases: ['Fayans paketi', 'Parke metrajı'],
    purpose: 'Dikdörtgen zeminin alanını ve gerekli tam paket sayısını bulur. Girdi en (m)|boy (m)|paket alanı (m²)|fire yüzdesi. Örnek 4|5|1,8|10',
    fields: [number('en', 'En (m)', '4', 0.001, 10000), number('boy', 'Boy (m)', '5', 0.001, 10000),
             number('paket', 'Bir paket (m²)', '1.8', 0.001, 10000), number('fire', 'Fire payı (%)', '10', 0, 100)],
    note: 'Fireyi istediğin oranda ekle. Paket sayısı yukarı yuvarlanır. Kesim ve döşeme düzeni ayrıca değerlendirilmelidir.',
    run(v) {
      const area = v.en * v.boy, required = area * (1 + v.fire / 100);
      const ratio = required / v.paket;
      const packs = Math.ceil(ratio - 4 * Number.EPSILON * ratio);
      return [['Gerekli paket', fmt(packs)], ['Zemin', display(area) + ' m²'],
              ['Fire dahil', display(required) + ' m²'], ['Alınan toplam alan', display(packs * v.paket) + ' m²']];
    }
  });
})();
