(() => {
  'use strict';

  // All rates and prices are inputs. Examples are illustrative, never live server data.
  const number = (key, label, example, min = 0, max = 1e12) =>
    ({ key, label, type: 'number', example, min, max });
  const count = (key, label, example, min = 0, max = 1e12) =>
    ({ ...number(key, label, example, min, max), type: 'integer' });
  const rate = (key, label, example) => number(key, label, example, 0, 100);
  const minutes = (key = 'dakika', label = 'Süre (dk)', example = '30') =>
    number(key, label, example, 0.001);
  const attempts = (example = '2000') => count('deneme', 'Deneme sayısı', example);
  const single = (example = '0,05') => rate('oran', 'Tek denemede şans (%)', example);
  const target = (example = '90') => rate('hedef', 'Hedef olasılık (%)', example);
  const fail = message => { throw new Error(message); };
  const safe = value => {
    if (!Number.isFinite(value) || Math.abs(value) > Number.MAX_SAFE_INTEGER)
      fail('Bu sonuç güvenilir hesaplama sınırını aşıyor. Daha küçük değerler gir.');
    return value;
  };
  const show = (value, digits = 4) => {
    safe(value);
    if (value !== 0 && Math.abs(value) < 10 ** -digits)
      return (value < 0 ? '> −' : '< ') + fmt(10 ** -digits, digits);
    return fmt(value, digits);
  };
  const zeny = value => show(value, 2) + ' Zeny';
  const duration = seconds => {
    if (safe(seconds) < 1) return seconds > 0 ? '< 1 sn' : '0 sn';
    const s = Math.round(seconds);
    return [[Math.floor(s / 86400), 'gün'], [Math.floor(s / 3600) % 24, 'sa'],
            [Math.floor(s / 60) % 60, 'dk'], [s % 60, 'sn']]
      .filter(([amount]) => amount).map(([amount, unit]) => fmt(amount) + ' ' + unit).join(' ');
  };
  // Avoid a spurious extra trial when log(a)/log(b) straddles an integer by one ulp.
  function nearInteger(value) {
    const rounded = Math.round(safe(value));
    return rounded && Math.abs(value - rounded) <= Math.min(1e-7, 8 * Number.EPSILON * Math.abs(value))
      ? rounded : value;
  }
  function trials(percent, goal) {
    if (!goal) return 0;
    if (!percent) fail('Şans %0 iken pozitif bir hedefe ulaşılamaz.');
    if (percent === 100) return 1;
    if (goal === 100) fail('Tek denemede şans %100 değilse hiçbir sonlu deneme sayısı başarıyı garanti etmez.');
    if (goal <= percent) return 1;
    return Math.max(2,Math.ceil(nearInteger(Math.log1p(-goal / 100) / Math.log1p(-percent / 100))));
  }
  // Keep both tails accurate for rare events. A rounded display must not promise certainty.
  function chance(percent, n, miss = false) {
    if (percent === 0 || n === 0) return miss ? '%100' : '%0';
    if (percent === 100) return miss ? '%0' : '%100';
    const logMiss = n * Math.log1p(-percent / 100);
    const result = 100 * (miss ? Math.exp(logMiss) : -Math.expm1(logMiss));
    if (result < 0.000001) return '< %0,000001';
    if (result > 99.999999) return '> %99,999999';
    return '%' + fmt(result, 6);
  }
  function rates(text) {
    const values = text.trim().split(/[\s;]+/u);
    if (!text.trim() || values.length > 64)
      fail('Boşlukla ayrılmış 1 ile 64 arasında yüzde değeri gir.');
    return values.map(token => {
      if (!/^\d+(?:[.,]\d+)?$/.test(token)) fail('Yüzdeleri boşlukla ayır. Örneğin 80 60 40.');
      const value = Number(token.replace(',', '.'));
      if (value > 100 || (!value && /[1-9]/.test(token))) fail('Her olasılığı %0 ile %100 arasında gir.');
      return value;
    });
  }
  function tool(spec) {
    register({ ...spec, run(v) {
      for (const f of spec.fields) {
        const x = v[f.key];
        if (f.type === 'integer' || f.type === 'number') {
          if (!Number.isFinite(x) || x < f.min || x > f.max ||
              (f.type === 'integer' && !Number.isSafeInteger(x)))
            fail('“' + f.label + '” alanındaki değeri kontrol et.');
        } else if (typeof x !== 'string' || !x.trim() ||
                   (f.options && !f.options.some(option => option[0] === x))) {
          fail('“' + f.label + '” alanı geçersiz.');
        }
      }
      return spec.run(v);
    }});
  }

  tool({
    id:'oyun-drop', name:'Drop olasılığı', aliases:['drop','ganimet şansı','düşme ihtimali'],
    purpose:'En az bir kez eşya düşme ihtimalini ve beklenen adedi bulur. Girdi şans yüzdesi|deneme. Örnek 0,05|2000',
    fields:[single(), attempts()],
    note:'Her denemede aynı şansla en fazla bir eşya düşer. Denemeler bağımsızdır. Beklenen adet uzun dönem ortalamasıdır.',
    run(v) {
      return [['En az bir drop', chance(v.oran, v.deneme)],
              ['Hiç düşmeme', chance(v.oran, v.deneme, true)],
              ['Beklenen adet', show(v.deneme * v.oran / 100, 6)],
              ['İlk drop için ortalama deneme', v.oran ? show(100 / v.oran, 2) : 'Düşmez']];
    }
  });

  tool({
    id:'oyun-hedef', name:'Hedef şans için deneme', aliases:['kaç deneme','hedef olasılık','deneme sayısı'],
    purpose:'En az bir başarı için gereken en az deneme sayısını hesaplar. Girdi tek deneme yüzdesi|hedef yüzdesi. Örnek 0,15|90',
    fields:[single('0,15'), target()],
    note:'Denemeler bağımsız ve eşit şanslıdır. Hedef olasılığa ulaşmak, o denemede başarıyı garanti etmez.',
    run(v) {
      const n = trials(v.oran, v.hedef);
      return [['Gerekli deneme', fmt(n)], ['Bu sayıda başarı ihtimali', chance(v.oran,n)],
              ['Bir deneme önce', n ? chance(v.oran,n-1) : 'Deneme gerekmiyor'],
              ['Hâlâ başarısız olma', chance(v.oran,n,true)]];
    }
  });

  tool({
    id:'oyun-zelstar', name:'Ragnarok Zelstar bütçesi', aliases:['zelstar','essence maliyeti','zelstar paketi'],
    purpose:'Hedef şans için paket bedelini ve NPC ücretini ayrı hesaplar. Girdi şans %|hedef %|bos veya dolu|stok|paketteki Zelstar|paket fiyatı|USD, TRY veya EUR|NPC Zeny. Örnek 0,15|50|bos|0|4|1,99|USD|100000',
    fields:[single('0,15'), target('50'),
      {key:'ilk', label:'İlk denemede eşya', type:'select', example:'bos',
       options:[['bos','Boş · Sıfırlama yok'],['dolu','Dolu · Sıfırlama gerekli']]},
      count('stok','Eldeki Zelstar','0'), count('paket','Paketteki Zelstar','4',1),
      number('fiyat','Bir paketin fiyatı','1,99'),
      {key:'birim',label:'Paket para birimi',type:'select',example:'USD',options:[['USD','USD'],['TRY','TL'],['EUR','EUR']]},
      count('npc','Her denemede NPC ücreti (Zeny)','100000')],
    note:'Oran ve ücretler örnektir. Her sıfırlama bir Zelstar tüketir. Bağımsız denemelerin tümünü yaparsan ödeyeceğin bütçe gösterilir. Erken başarıda daha az harcayabilirsin.',
    run(v) {
      const n = trials(v.oran,v.hedef);
      const needed = Math.max(0,n - (v.ilk === 'bos' ? 1 : 0));
      const missing = Math.max(0,needed-v.stok);
      const packs = Math.ceil(missing/v.paket);
      const left = missing ? (v.paket - missing%v.paket)%v.paket : v.stok-needed;
      const cents = nearInteger(v.fiyat * 100);
      if (!Number.isInteger(cents)) fail('Paket fiyatını en fazla iki ondalık basamakla gir.');
      return [['Paket alış tutarı', fmt(safe(cents * packs) / 100,2) + ' ' + v.birim],
              ['NPC toplam ücreti', zeny(n*v.npc)],
              ['Gerekli deneme', fmt(n)], ['Ulaşılan şans', chance(v.oran,n)],
              ['Tüketilecek Zelstar', fmt(needed)], ['Alınacak tam paket', fmt(packs)],
              ['Kalan Zelstar', fmt(left)]];
    }
  });

  tool({
    id:'oyun-essence', name:'Job Essence havuzu', aliases:['job essence','essence şansı','sage seçenekleri'],
    purpose:'Aynı atışta birbirini dışlayan istenen Essence seçeneklerinin toplam şansını bulur. Girdi boşlukla ayrılmış yüzdeler|deneme. Örnek 0,05 0,025 0,05 0,025|462',
    fields:[{key:'oranlar',label:'İstenen sonuçların yüzdeleri',type:'text',example:'0,05 0,025 0,05 0,025'}, attempts('462')],
    note:'Yalnızca aynı havuzdaki farklı sonuçları birer kez yaz. Birlikte çıkabilen slotları toplama. Örnek oranları kendi sunucunda doğrula.',
    run(v) {
      const choices = rates(v.oranlar);
      const total = nearInteger(choices.reduce((sum,p) => sum+p,0));
      if (total > 100) fail('Aynı havuzdaki sonuçların toplamı %100’ü aşamaz.');
      return [['İstenenlerden en az biri', chance(total,v.deneme)],
              ['Tek denemede toplam şans', chance(total,1)],
              ['İstenen seçenek sayısı', fmt(choices.length)],
              ['Beklenen isabet', show(total*v.deneme/100,6)]];
    }
  });

  tool({
    id:'oyun-farm', name:'Farm ve ganimet verimi', aliases:['farm','saatlik ganimet','kasma verimi'],
    purpose:'Bir oyun oturumunun saatlik net Zeny, av ve ganimet hızını bulur. Girdi dakika|kesilen yaratık|ganimet adedi|brüt Zeny|gider Zeny. Örnek 45|600|120|750000|90000',
    fields:[minutes('dakika','Süre (dk)','45'),count('av','Kesilen yaratık','600'),count('ganimet','Ganimet adedi','120'),
            count('gelir','Toplam gelir (Zeny)','750000'),count('gider','İksir ve diğer giderler (Zeny)','90000')],
    note:'Satış gelirini bir kez say. Süreye molaları da eklersen oturumun gerçek saatlik ortalamasını görürsün.',
    run(v) {
      const perHour = 60/v.dakika, net = v.gelir-v.gider;
      return [['Saatlik net', zeny(net*perHour)], ['Oturum neti', zeny(net)],
              ['Saatlik av', show(v.av*perHour,2)], ['Saatlik ganimet', show(v.ganimet*perHour,2)],
              ['100 av başına ganimet', v.av ? show(100*v.ganimet/v.av,2) : 'Av kaydı yok']];
    }
  });

  tool({
    id:'oyun-vending', name:'Vending kârı', aliases:['vending','pazar komisyonu','tezgâh kârı'],
    purpose:'Ragnarok satış kârı, komisyon ve başabaş fiyatını hesaplar. Girdi adet|birim alış|birim satış|komisyon %|sabit gider. Örnek 30|900|1500|3|500',
    fields:[count('adet','Satılan adet','30',1), count('alis','Birim alış (Zeny)','900'),
            count('satis','Birim satış (Zeny)','1500'), rate('kesinti','Komisyon (%)','3'),
            count('gider','Toplam sabit gider (Zeny)','500')],
    note:'Komisyon brüt satış tutarına uygulanır. Sunucuya özgü vergi dilimi ve yuvarlama yoktur. Başabaş fiyatı tam Zeny’ye yukarı yuvarlanır.',
    run(v) {
      const gross = safe(v.satis*v.adet), cost = safe(v.alis*v.adet+v.gider);
      const commission = nearInteger(gross*(v.kesinti/100));
      const minimum = v.kesinti === 100 ? (cost ? 'Mümkün değil' : zeny(0))
        : zeny(Math.ceil(nearInteger(cost/v.adet/(1-v.kesinti/100))));
      return [['Net kâr', zeny(gross-commission-cost)], ['Brüt satış', zeny(gross)],
              ['Komisyon', zeny(commission)], ['Alış ve gider', zeny(cost)],
              ['Başabaş birim fiyatı', minimum]];
    }
  });

  tool({
    id:'oyun-stok', name:'Auto Hunt stok süresi', aliases:['stok bitişi','auto hunt','iksir süresi'],
    purpose:'Gözlenen tüketimle iksir veya mühimmatın ne kadar dayanacağını bulur. Girdi eldeki adet|yedek adet|harcanan adet|ölçüm dakikası. Örnek 850|50|120|30',
    fields:[count('stok','Kalan stok','850'), count('yedek','Ayıracağın yedek','50'),
            count('tuketim','Ölçümde tüketilen adet','120'), minutes('dakika','Ölçüm süresi (dk)')],
    note:'Tüketim hızının sabit kaldığı varsayılır. Son eşyanın tüketilmesi ile verdiği etkinin bitişi farklı zamanlar olabilir.',
    run(v) {
      if (v.yedek > v.stok) fail('Yedek adedi mevcut stoktan fazla olamaz.');
      const time = amount => !amount ? '0 sn' : v.tuketim
        ? duration(amount / v.tuketim * v.dakika * 60) : 'Tüketim gözlenmedi';
      return [['Yedek sınıra kadar', time(v.stok-v.yedek)], ['Tamamen bitişe kadar', time(v.stok)],
              ['Saatlik tüketim', show(v.tuketim*60/v.dakika,2)], ['Kullanılabilir adet', fmt(v.stok-v.yedek)]];
    }
  });

  tool({
    id:'oyun-xp', name:'Seviye için XP', aliases:['xp süresi','level atlama','exp hesabı'],
    purpose:'Mevcut hızla XP hedefine kalan oyun süresini hesaplar. Girdi mevcut XP|hedef XP|ölçümde kazanılan XP|dakika. Örnek 350000|1000000|52000|15',
    fields:[count('mevcut','Mevcut XP','350000'), count('hedef','Hedef XP','1000000',1),
            count('kazanc','Kazanılan XP','52000'),minutes('dakika','Ölçüm süresi (dk)','15')],
    note:'Mevcut ve hedef XP aynı başlangıç noktasından sayılmalı. Seviye tablosu, bonus değişimi veya ölüm cezası eklenmez.',
    run(v) {
      const left = Math.max(0,v.hedef-v.mevcut);
      return [['Kalan süre', !left ? 'Hedef tamamlandı' : v.kazanc ? duration(left/v.kazanc*v.dakika*60) : 'XP kazanımı yok'],
              ['Kalan XP', fmt(left)], ['Saatlik XP', show(v.kazanc*60/v.dakika,2)],
              ['İlerleme', chance(100*Math.min(1,v.mevcut/v.hedef),1)]];
    }
  });

  tool({
    id:'oyun-yukseltme', name:'Ekipman yükseltme zinciri', aliases:['upgrade','refine','yükseltme maliyeti'],
    purpose:'Her başarısızlıkta sıfıra dönen yükseltmenin beklenen maliyetini bulur. Girdi sırayla basamak yüzdeleri|deneme Zeny|yeni eşya Zeny. Örnek 80 60 40|10000|300000',
    fields:[{key:'oranlar',label:'Sırayla basamak şansları (%)',type:'text',example:'80 60 40'},
            count('ucret','Her adımın maliyeti (Zeny)','10000'),
            count('yenile','Başarısızlıkta yenileme (Zeny)','300000')],
    note:'İlk eşya elinde. Her başarısızlıkta zincir başa döner ve yenileme bedeli ödenir. Koruma, kademe düşüşü veya artan şans yok. Sonuç uzun dönem ortalamasıdır.',
    run(v) {
      const steps = rates(v.oranlar);
      if (steps.includes(0)) fail('Şansı %0 olan bir basamak geçilemez.');
      // Each earlier step is paid again on a failed later step.
      let chains = 1, calls = 0;
      for (let i = steps.length-1; i >= 0; i--) {
        chains = safe(chains * (100/steps[i]));
        calls = safe(calls + chains);
      }
      const fees = safe(calls*v.ucret), renewals = safe((chains-1)*v.yenile);
      return [['Beklenen toplam maliyet', zeny(fees + renewals)],
              ['Tek zincirde tam başarı', chance(100/chains,1)],
              ['Beklenen adım denemesi', show(calls,2)],
              ['Beklenen yeniden başlama', show(chains-1,2)],
              ['Adım ücretleri', zeny(fees)], ['Yenileme bedelleri', zeny(renewals)]];
    }
  });

  tool({
    id:'oyun-dps', name:'DPS ve hedef süresi', aliases:['dps','saniyelik hasar','boss kesme süresi'],
    purpose:'Ölçülmüş hasardan aktif ve genel DPS ile hedef süresini bulur. Girdi toplam hasar|toplam sn|saldırısız sn|hedef HP. Örnek 1800000|60|15|6000000',
    fields:[number('hasar','Ölçülen toplam hasar','1800000'),number('sure','Toplam süre (sn)','60',0.001),
            number('bekleme','Saldırısız süre (sn)','15'),number('can','Hedefin kalan HP değeri','6000000',1)],
    note:'Yalnızca ölçülmüş hasarı kullan. Hasar gizlenmişse vuruş sayısından DPS bulunamaz. Tahmin, aynı saldırı temposu sürerken hedefin can yenilemediğini varsayar.',
    run(v) {
      if (v.bekleme >= v.sure) fail('Saldırısız süre toplam süreden kısa olmalı.');
      const dps = v.hasar/v.sure;
      return [['Genel DPS', show(dps,2)], ['Saldırı sırasında DPS', show(v.hasar/(v.sure-v.bekleme),2)],
              ['Hedefe kalan süre', dps ? duration(v.can/dps) : 'Hasar yok'],
              ['Aktif süre oranı', '%' + fmt(100*(v.sure-v.bekleme)/v.sure,2)]];
    }
  });

  tool({
    id:'oyun-parti', name:'Parti ganimet paylaşımı', aliases:['parti payı','zeny bölüş','loot paylaşımı'],
    purpose:'Ortak masrafı çıkarır, kalan tam Zeny tutarını kayıpsız ve eşit dağıtır. Girdi toplam Zeny|gider Zeny|kişi. Örnek 1000000|50000|6',
    fields:[count('toplam','Toplam gelir (Zeny)','1000000'),count('gider','Ortak gider (Zeny)','50000'),
            count('kisi','Partideki kişi sayısı','6',1)],
    note:'Ortak gider önce karşılanır. Kalan Zeny bölünemiyorsa eşitliği korumak için en fazla birer Zeny farkla dağıtılır.',
    run(v) {
      const total = v.toplam-v.gider;
      if (total < 0) fail('Gelir ortak gideri karşılamıyor. Dağıtılabilecek Zeny yok.');
      const base = Math.floor(total/v.kisi), extra = total%v.kisi;
      const rows = [['Dağıtılacak tutar', zeny(total)], [fmt(v.kisi-extra)+' kişinin her birine', zeny(base)]];
      if (extra) rows.push(['Diğer '+fmt(extra)+' kişinin her birine', zeny(base+1)]);
      rows.push(['Dağıtılan toplam',zeny(base*v.kisi+extra)]);
      return rows;
    }
  });

  tool({
    id:'oyun-creta-idle', name:'CRETA boşta balık geliri', aliases:['idle balık','creta afk','balık geliri'],
    purpose:'CRETA için boşta avı süre ve çanta sınırlarıyla tahmin eder. Girdi balık/dk|verim %|geçen dk|sınır dk|boş kapasite|balık değeri. Örnek 12|50|600|480|1500|35',
    fields:[number('hiz','Aktif av (balık/dk)','12'),rate('verim','Boşta av verimi (%)','50'),
            number('sure','Boşta geçen süre (dk)','600'),number('sinir','Boşta av sınırı (dk)','480'),
            count('yer','Boş kapasite (balık)','1500'),number('deger','Ortalama balık değeri','35')],
    note:'Sabit av hızıyla tamamlanan balıklar sayılır. Çanta dolunca av durur. Otomatik satış, tür dağılımı ve ek bonuslar yoktur. Kendi oyun değerlerini gir.',
    run(v) {
      const credited = Math.min(v.sure,v.sinir), speed = v.hiz*(v.verim/100);
      const potential = Math.floor(nearInteger(credited*speed));
      const fish = Math.min(potential,v.yer);
      return [['Çantaya giren balık',fmt(fish)], ['Tahmini satış değeri',show(fish*v.deger,2)],
              ['Hesaba katılan süre',duration(credited*60)], ['Sınır dışı süre',duration((v.sure-credited)*60)],
              ['Çantaya sığmayan av',fmt(potential-fish)],
              ['Çantanın dolma süresi',!v.yer ? 'Dolu' : speed && fish===v.yer ? duration(v.yer/speed*60) : 'Dolmaz']];
    }
  });

  tool({
    id:'oyun-creta-koleksiyon', name:'CRETA koleksiyon eşiği', aliases:['balık koleksiyonu','creta hedef','balık açma'],
    purpose:'Toplam ve bölge av eşiğine kalan aktif süreyi birlikte tahmin eder. Girdi toplam av|toplam hedef|bölge avı|bölge hedefi|balık/dk|bölge payı %. Örnek 600|1000|80|200|10|25',
    fields:[count('toplam','Toplam av','600'),count('hedef','Toplam av hedefi','1000'),
            count('bolge','Bölgedeki av','80'),count('esik','Bölge av hedefi','200'),
            number('hiz','Aktif av (balık/dk)','10'),rate('pay','Bölgenin avlardaki payı (%)','25')],
    note:'Bölgedeki her av toplam sayacı da artırır. Süreler birlikte ilerler. Sabit hız ve bölge payı varsayılır. Nadir tür ve diğer açılma şartları ayrıca kontrol edilmeli.',
    run(v) {
      if (v.bolge > v.toplam) fail('Bölge avı toplam av sayısını aşamaz.');
      const need = Math.max(0,v.hedef-v.toplam), local = Math.max(0,v.esik-v.bolge);
      const rows = [['Eksik toplam av',fmt(need)], ['Bölgede eksik av',fmt(local)]];
      if (!need && !local) return [['İki eşik','Tamamlandı'],...rows];
      if (!v.hiz || (!v.pay && local)) return [['Kalan süre',!v.hiz ? 'Av hızı sıfır' : 'Bölgeye av payı ayır'],...rows];
      const byRegion = local ? Math.ceil(nearInteger(local*100/v.pay)) : 0;
      const needed = Math.max(need,byRegion);
      return [['Kalan aktif süre',duration(needed/v.hiz*60)], ['Tahmini yeni av',fmt(needed)],
              ['Belirleyici eşik',need===byRegion ? 'İkisi birlikte' : need>byRegion ? 'Toplam av' : 'Bölge avı'],...rows];
    }
  });

  tool({
    id:'oyun-kritik', name:'Kritik ve isabet hasarı', aliases:['kritik hasar','kritik dps','isabet hesabı'],
    purpose:'İsabet ve kritik şansına göre saldırı başına ortalama hasarı ve DPS değerini bulur. Girdi normal hasar|isabet %|kritik %|kritik çarpanı|saldırı/sn. Örnek 850|90|25|1,5|2',
    fields:[number('normal','Normal vuruş hasarı','850'),rate('isabet','İsabet ihtimali (%)','90'),
            rate('kritik','İsabette kritik ihtimali (%)','25'),number('carpan','Kritik çarpanı','1,5',1),
            number('hiz','Saniyedeki saldırı','2')],
    note:'Önce isabet, ardından kritik kontrolü yapılır. Iska sıfır hasar verir. Normal hasara savunma etkisini kendin dahil et.',
    run(v) {
      const normal = v.normal*(v.isabet/100), bonus = normal*(v.kritik/100)*(v.carpan-1);
      return [['Beklenen DPS',show((normal+bonus)*v.hiz,2)],
              ['Saldırı başına hasar',show(normal+bonus,2)], ['Kritiğin DPS katkısı',show(bonus*v.hiz,2)],
              ['Tüm saldırılarda kritik',chance(v.isabet*v.kritik/100,1)]];
    }
  });

  tool({
    id:'oyun-uretim', name:'Üretmek mi satın almak mı', aliases:['craft maliyeti','üretim kârı','üretim karşılaştırma'],
    purpose:'Tarif başarısına göre beklenen birim maliyeti pazarla karşılaştırır. Girdi malzeme Zeny|işçilik Zeny|başarı %|çıkan adet|birim pazar fiyatı. Örnek 45000|5000|80|5|15000',
    fields:[count('malzeme','Deneme başı malzeme (Zeny)','45000'),count('ucret','Deneme başı işçilik (Zeny)','5000'),
            rate('sans','Başarı ihtimali (%)','80'),count('adet','Başarı başına ürün','5',1),
            count('pazar','Pazar birim fiyatı (Zeny)','15000')],
    note:'Her denemede malzeme ve işçilik tamamen tüketilir. Başarılar bağımsızdır. İlk başarılı partide gerçek harcama ortalamadan farklı olabilir.',
    run(v) {
      if (!v.sans) fail('Başarı şansı %0 iken üretimle ürün elde edilemez.');
      const batch = safe((v.malzeme+v.ucret)*100/v.sans);
      const unit = nearInteger(batch/v.adet), diff = v.pazar-unit;
      return [['Beklenen birim maliyet',zeny(unit)],
              ['Ortalama karşılaştırma',diff===0 ? 'Maliyetler eşit' : diff>0 ? 'Üretim daha ucuz' : 'Pazar daha ucuz'],
              ['Birim başına fark',zeny(Math.abs(diff))], ['Başarılı partiye kadar maliyet',zeny(batch)]];
    }
  });

  tool({
    id:'oyun-boss', name:'Boss doğma aralığı', aliases:['boss saati','mvp saati','respawn'],
    purpose:'Kesim saatine göre boss için en erken ve en geç doğma saatini bulur. Girdi kesim saati|en az dk|en çok dk. Örnek 23:45|30|90',
    fields:[{key:'saat',label:'Kesim saati',type:'time',example:'23:45'},
            count('alt','En erken (dk)','30'),count('ust','En geç (dk)','90')],
    note:'Saatleri aynı oyun saatine göre gir. Gece yarısını aşan sonuçlarda gün farkı görünür. Doğma dağılımı bilinmediğinden ortalama saat tahmin edilmez.',
    run(v) {
      if (!/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(v.saat)) fail('Saati 24 saat düzeninde gir. Örneğin 23:45.');
      if (v.ust<v.alt) fail('En geç doğma süresi en erken süreden kısa olamaz.');
      const [hour,minute] = v.saat.split(':').map(Number);
      function clock(wait) {
        const total = hour*60+minute+wait;
        const days = Math.floor(total/1440);
        const time = [Math.floor(total/60)%24,total%60].map(n => String(n).padStart(2,'0')).join(':');
        return time + (days ? ' (+'+fmt(days)+' gün)' : '');
      }
      return [['En erken',clock(v.alt)],['En geç',clock(v.ust)],['Aralık genişliği',duration((v.ust-v.alt)*60)]];
    }
  });
})();
