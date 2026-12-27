(() => {
    const n=(key,label,example,min=0,max=1e12)=>({key,label,example:String(example),min,max});
    const i=(key,label,example,min=1,max=1e9)=>({...n(key,label,example,min,max),type:'integer'});
    const t=(key,label,example)=>({key,label,type:'text',example});
    const add=(id,name,aliases,purpose,fields,note,run)=>register({id:'std-'+id,name,aliases,purpose,fields,note,run});
    const gb=bytes=>fmt(bytes/1e9,5)+' GB';
    const gib=bytes=>fmt(bytes/2**30,5)+' GiB';
    function duration(s) {
        const ms=Math.round(s*1000);
        if (!Number.isSafeInteger(ms)) throw new Error('Bu süre çok uzun.');
        const pad=value=>String(value).padStart(2,'0');
        return [Math.floor(ms/3600000),Math.floor(ms/60000)%60,Math.floor(ms/1000)%60].map(pad).join(':')+
             (ms%1000 ? ','+String(ms%1000).padStart(3,'0') : '');
    }
    const pixels=(width,height)=>fmt(width)+' × '+fmt(height)+' px';
    const wh=()=>[i('w','Genişlik (px)',1920,1,100000),i('h','Yükseklik (px)',1080,1,100000)];
    const seconds=()=>n('s','Süre (saniye)',13,0.001,1e8);
    const fps=()=>n('fps','Kare hızı (fps)',24,0.001,10000);
    const audio=()=>n('audio','Ses (kbps)',192,0,100000);
    const gcd=(a,b)=> b ? gcd(b,a%b) : a;
    function nearInteger(x) {
        const r=Math.round(x);
        return Math.abs(x-r)<=Math.min(1e-7,4*Number.EPSILON*Math.abs(x)) ? r:x;
    }

    add('bellek','Model Belleği',['VRAM hesabı','LLM belleği','GGUF boyutu'],
        'Model ağırlıklarının yaklaşık RAM ve VRAM boyutunu hesaplar. Girdi milyar parametre|parametre başına ortalama bit. Örnek 35|4,5',
        [n('b','Parametre (milyar)',35,0.000001,100000),n('bits','Ortalama bit',4.5,0.001,64)],
        'Tüm ağırlıkların ham boyutu. MoE modellerinde toplam parametreyi gir. KV önbelleği, çalışma alanı ve dosya ek yükü ayrıca yer kaplar.',
        v=>[['Ağırlık tahmini',gib(v.b*1e9*v.bits/8)],['Ondalık boyut',gb(v.b*1e9*v.bits/8)],['FP16 karşılığı',gib(v.b*2e9)]]);

    add('kv','KV Önbelleği',['KV cache','Bağlam belleği'],
        'Standart attention için KV önbellek boyutunu tahmin eder. Girdi katman|KV başlığı|başlık boyutu|token|eleman başına bayt. Örnek 32|8|128|32768|2',
        [i('l','Katman sayısı',32,1,10000),i('h','KV başlığı',8,1,10000),i('d','Başlık boyutu',128,1,10000),
         i('ctx','Bağlam (token)',32768),n('size','Eleman başına bayt',2,0.01,8)],
        'Tek oturumda K ve V boyutları eşit kabul edilir. Kayar pencere, hibrit mimari, sıkıştırma ve ek bellek giderleri hariç.',
        v=>{const b=2*v.l*v.h*v.d*v.size;return [['Tahmini KV belleği',gib(b*v.ctx)],['Token başına',fmt(b/1024)+' KiB'],['İki aynı oturum',gib(2*b*v.ctx)]];});

    add('hiz','Token Süresi',['Üretim süresi','Token hızı','LLM hızı'],
        'Yerel modelin kaç saniyede yanıt üreteceğini tahmin eder. Girdi üretilecek token|saniyede token. Örnek 1312|57,4',
        [i('tokens','Üretilecek token',1312),n('speed','Token/sn',57.4,0.001,1e7)],
        'Sabit üretim hızına göre hesaplanır. İstemi işleme, modeli yükleme ve ilk token beklemesi hariç.',
        v=>[['Tahmini süre',duration(v.tokens/v.speed)],['Saniye',fmt(v.tokens/v.speed,3)],['Bir dakikada',fmt(v.speed*60)+' token']]);

    add('baglam','Bağlam Bütçesi',['Token bütçesi','Context window','Kalan token'],
        'Modelde kalan token alanını ve sığabilecek ek metni hesaplar. Girdi bağlam|kullanılan|yanıta ayrılan|parça boyutu. Örnek 131072|37622|8192|2048',
        [i('ctx','Bağlam limiti',131072),i('used','Kullanılan token',37622,0),i('reserve','Yanıt payı',8192,0),i('chunk','Bir parçanın token sayısı',2048)],
        'Token sayılarını kullandığın modelden al. Sistem istemi ve araçlar dahil tüm girdiyi kullanılan alana kat.',
        v=>{const free=v.ctx-v.used-v.reserve;return [[free>=0?'Ek girdi alanı':'Bütçe aşımı',fmt(Math.abs(free))+' token'],['Sığan tam parça',fmt(Math.max(0,Math.floor(free/v.chunk)))],['Yanıt dahil kullanım','%'+fmt(100*(1-free/v.ctx),2)]];});

    add('karsilastir','Model Hız Karşılaştırması',['Token kıyası','LLM karşılaştırma'],
        'İki üretim hızını aynı çıktı için kıyaslar. Girdi ilk hız|ikinci hız|token sayısı. Örnek 24|57,4|4096',
        [n('a','İlk model (token/sn)',24,0.001,1e7),n('b','İkinci model (token/sn)',57.4,0.001,1e7),i('total','Çıktı (token)',4096)],
        'Aynı sayıda token varsayar. Modeller farklı metinleri farklı sayıda tokene bölebilir.',
        v=>[['İkinci modelin hız oranı',fmt(v.b/v.a,3)+'×'],['İlk süre',duration(v.total/v.a)],['İkinci süre',duration(v.total/v.b)],[v.b>=v.a?'Kazanılan süre':'Ek süre',duration(Math.abs(v.total/v.a-v.total/v.b))]]);

    add('bitrate','Video Bit Hızı',['Video sıkıştırma','Bitrate hesabı','Hedef dosya boyutu'],
        'Hedef MB sınırına sığmak için ortalama video bitrate değerini tahmin eder. Girdi hedef MB|saniye|ses kbps|pay yüzdesi. Örnek 25|60|128|3',
        [n('mb','Hedef boyut (MB)',25,0.001,1e9),n('s','Süre (saniye)',60,0.001,1e8),audio(),n('margin','Ek yük payı (%)',3,0,99.99)],
        'MB ondalıktır. Ek yük payını sen belirle. Kodlayıcı ve kapsayıcıya göre gerçek boyut değişebilir.',
        v=>{const total=nearInteger(v.mb*8000/v.s*(100-v.margin)/100);
            const available=Math.floor(nearInteger(total-v.audio));
            if (available<1) throw new Error('Videoya 1 kbps bile kalmıyor. Hedef boyutu büyüt veya ses hızını azalt.');
            return [['Video için üst hedef',fmt(available)+' kbps'],['Ses ve video toplamı',fmt(available+v.audio,2)+' kbps'],['Ek yüke ayrılan',fmt(v.mb*v.margin/100)+' MB']];});

    add('video','Video Boyutu',['Video dosya boyutu','Kayıt alanı'],
        'Video ve ses akışının kaplayacağı alanı tahmin eder. Girdi saniye|video Mbps|ses kbps. Örnek 180|12|192',
        [seconds(),n('video','Video (Mbps)',12,0.00001,1e6),audio()],
        'Ortalama bit hızından hesaplanır. Kapsayıcı, altyazı ve ek ses kanalları hariç.',
        v=>{const rate=v.video+v.audio/1000;return [['Tahmini boyut',fmt(v.s*rate/8,3)+' MB'],['İkili birim',gib(v.s*rate*125000)],['Saat başına',gb(3600*rate*125000)]];});

    add('kare','Kare Sayısı',['FPS hesabı','Animasyon planı','Video kareleri'],
        'Video ya da animasyon süresini kare sayısına çevirir. Girdi saniye|fps. Örnek 13|24',
        [seconds(),fps()],'En yakın tam kareye yuvarlar. Sabit kare hızı varsayar.',
        v=>{const k=Math.round(nearInteger(2*v.s*v.fps)/2);return [['Toplam kare',fmt(k)],['Bir kare',fmt(1000/v.fps,5)+' ms'],['Tam karelerle süre',fmt(k/v.fps,6)+' sn']];});

    add('montaj','Montaj Süresi',['Klip birleştirme','Geçiş süresi','Klip süreleri'],
        'Klip sürelerini toplar, bitişik kliplerin geçiş çakışmasını düşer. Girdi noktalı virgülle saniyeler|geçiş saniyesi. Örnek 5;3,5;6|0,75',
        [t('clips','Klipler (sn, noktalı virgülle)','5;3,5;6'),n('overlap','Her geçişin örtüşmesi (sn)',0.75,0,1e7)],
        'Orta kliplerde iki geçiş üst üste binemez. Düz kesme için geçişi sıfır gir.',
        v=>{const clips=v.clips.split(';').map(s=>parseValue(n('clip','Klip süresi',1,0.001,1e7),s));
            if(clips.some((s,k)=>s<v.overlap*((k>0)+(k<clips.length-1)))) throw new Error('Geçişler klip sürelerine sığmıyor.');
            const sum=clips.reduce((a,b)=>a+b), cut=(clips.length-1)*v.overlap;
            return [['Montaj süresi',duration(sum-cut)],['Ham süre',duration(sum)],['Örtüşme',duration(cut)],['Klip sayısı',fmt(clips.length)]];});

    add('oynatma','Oynatma Hızı',['Ağır çekim','Video hızlandırma','Timelapse'],
        'Hız çarpanıyla yeni süreyi ve ağır çekimde gereken kaynak fps değerini hesaplar. Girdi saniye|hız çarpanı|çıktı fps. Örnek 90|0,25|30',
        [seconds(),n('x','Hız çarpanı',0.25,0.0001,1e5),fps()],
        'Yavaşlatmada kare tekrarı veya ara kare üretimi olmadan gereken en düşük ortalama kaynak hızını gösterir.',
        v=>[['Yeni süre',duration(v.s/v.x)],['Gerekli kaynak hızı',fmt(v.fps/v.x)+' fps'],['Oynatma','%'+fmt(v.x*100)]]);

    add('oran','En Boy Oranı',['Çözünürlük hesapla','Orantılı boyutlandırma'],
        'Görüntü oranını bulur, yeni genişliğe göre yüksekliği hesaplar. Girdi genişlik|yükseklik|yeni genişlik. Örnek 1920|1080|1280',
        [...wh(),i('newW','Yeni genişlik (px)',1280,1,100000)],
        'Yüksekliği en yakın tam piksele yuvarlar. Görseli değiştirmez.',
        v=>{const d=gcd(v.w,v.h),h=Math.round(v.newW*v.h/v.w);
            if (!h) throw new Error('Yeni yükseklik bir pikselden küçük. Genişliği artır.');
            return [['Yeni boyut',pixels(v.newW,h)],['Orijinal oran',v.w/d+':'+v.h/d],['Ölçek','%'+fmt(v.newW*100/v.w,2)]];});

    add('kirp','Kırpma Planı',['Merkezden kırpma','Dikey video','Kareye kırp'],
        'Görselden hedef oranda merkez kırpımı için piksel sınırlarını verir. Girdi genişlik|yükseklik|hedef en|hedef boy. Örnek 1920|1080|9|16',
        [...wh(),i('x','Hedef en',9,1,100000),i('y','Hedef boy',16,1,100000)],
        'Oranı tam koruyan en büyük tam piksel alanı seçer. Kalan tek piksel sağa veya alta gider.',
        v=>{const d=gcd(v.x,v.y),x=v.x/d,y=v.y/d,r=Math.floor(Math.min(v.w/x,v.h/y));
            if(!r) throw new Error('Bu oran kaynak görüntüye sığmıyor.');
            return [['Kırpılmış alan',pixels(x*r,y*r)],['Soldan başlangıç',Math.floor((v.w-x*r)/2)+' px'],['Üstten başlangıç',Math.floor((v.h-y*r)/2)+' px'],['Korunan alan','%'+fmt(x*r*y*r*100/(v.w*v.h),2)]];});

    function rgb(raw) {
        let hex=raw.trim().replace(/^#/,'');
        if (/^[0-9a-f]{3}$/i.test(hex)) hex=Array.from(hex,c=>c+c).join('');
        if (!/^[0-9a-f]{6}$/i.test(hex)) throw new Error('Üç veya altı haneli HEX renk gir.');
        return hex.match(/../g).map(s=>parseInt(s,16));
    }
    const hex=values=>'#'+values.map(k=>k.toString(16).padStart(2,'0')).join('').toUpperCase();
    const color=()=>t('color','HEX renk','#82F0D0');
    add('renk','Renk Paleti',['HEX RGB','Renk tonları'],
        'HEX kodunu RGB ve ters renge çevirir, açık ve koyu tonlar oluşturur. Girdi HEX renk. Örnek #82F0D0',
        [color()],'Açık ve koyu tonlar, sRGB kanallarında beyaz ve siyah ile %25 karışım kullanır.',
        v=>{const c=rgb(v.color);return [['Ana renk',hex(c)],['RGB','rgb('+c.join(', ')+')'],['Ters renk',hex(c.map(k=>255-k))],['Açık ton',hex(c.map(k=>Math.round(k*0.75+255*0.25)))],['Koyu ton',hex(c.map(k=>Math.round(k*0.75)))]];});

    add('kontrast','Renk Kontrastı',['Kontrast oranı','Metin kontrastı'],
        'İki opak HEX rengin bağıl parlaklık oranını hesaplar. Girdi yazı rengi|zemin rengi. Örnek #82F0D0|#0C1017',
        [color(),t('bg','Zemin rengi','#0C1017')],'sRGB kanallarını doğrusallaştırıp bağıl parlaklıkları karşılaştırır. Saydamlık ve doku hesaba katılmaz.',
        v=>{const lum=s=>rgb(s).reduce((sum,k,j)=>{const c=k/255;return sum+[0.2126,0.7152,0.0722][j]*(c<=0.04045?c/12.92:((c+0.055)/1.055)**2.4);},0);
            const a=lum(v.color),b=lum(v.bg);
            return [['Kontrast',(fmt((Math.max(a,b)+0.05)/(Math.min(a,b)+0.05),4))+':1'],['Yazı parlaklığı','%'+fmt(100*a,3)],['Zemin parlaklığı','%'+fmt(100*b,3)]];});

    add('aktarma','Aktarım Süresi',['İndirme süresi','Dosya transferi','Yükleme süresi'],
        'Bir dosyanın sabit hızla taşınma süresini tahmin eder. Girdi dosya GB|hız Mbps. Örnek 21|100',
        [n('size','Boyut (GB)',21,0.000001,1e7),n('rate','Hız (Mbps)',100,0.001,1e9)],
        'GB ondalıktır. Gerçek aktarım başlatılmaz. Hız değişimi ve protokol gideri hariç.',
        v=>[['Tahmini süre',duration(v.size*8000/v.rate)],['Saniyede',fmt(v.rate/8)+' MB'],['Saatte',fmt(v.rate*0.45)+' GB']]);

    add('ses','Ham Ses Boyutu',['PCM boyutu','WAV boyutu'],
        'Sıkıştırılmamış ses kaydının ham boyutunu bulur. Girdi saniye|örnekleme Hz|bit|kanal. Örnek 120|48000|24|2',
        [seconds(),i('hz','Örnekleme (Hz)',48000,1,1e6),i('bits','Örnek başına bit',24,1,64),i('channels','Kanal',2,1,256)],
        'PCM verisini paketlenmiş kabul eder. Dosya başlığı, dolgu ve sıkıştırma hariç.',
        v=>{const rate=v.hz*v.bits*v.channels;return [['Ses verisi',fmt(rate*v.s/8e6,5)+' MB'],['Bit hızı',fmt(rate/1000)+' kbps'],['İkili birim',fmt(rate*v.s/8/2**20,5)+' MiB']];});
})();
