# Yörünge 0.33.0

> [!WARNING]
> **Yörünge tamamen deneyseldir.** Ajanlar dosyaları değiştirebilir ve terminal komutları çalıştırabilir. İlk denemelerinizi projenizin bir kopyasında yapın ve onay vermeden önce önerilen işlemleri inceleyin.

[MIT Lisansı](LICENSE) · © 2026 PrensCin

Apple Silicon ve macOS 14 veya üzeri için bağımsız SwiftUI istemcisi. Model ve üçüncü taraf CLI programları pakete dahil edilmez.

Yörünge ile LM Studio’daki modellerle sohbet edebilir, EVREN, Codex ve Claude CLI üzerinden projelerinizde çalışabilir ve kendi araçlarınızı oluşturabilirsiniz.

## Hızlı başlangıç

Apple Silicon işlemcili bir Mac’te Apple Command Line Tools ve Python 3 kurulu olmalı. Depo dizininde çalıştırın.

```sh
./build.sh
open "build/Yörünge.app"
```

İlk bağlantı için [LM Studio kurulumuna](#lm-studio-ve-yörüngenin-kendi-ajanıyla-başlama), doğrulama için [derleme ve testlere](#derleme-ve-test) bakın.

## Araç Mutfağı ve Araç Ajanı

Sol menüde **Araç Mutfağı**’nı seçin veya **⇧⌘M** ile açın. Bu pencerenin sohbeti ve etkinlik kaydı ana sohbetlerden ayrıdır.

| Bölüm | Nasıl kullanılır? |
| --- | --- |
| Keşif sohbeti | Yerel modelinizi seçin. “Kutunun enini, boyunu ve yüksekliğini santimetre olarak alıp hacmini litreye çeviren bir araç yap” yazın. Model mevcut bir aracı seçebilir, açıklama isteyebilir veya yeni bir araç önerebilir. |
| Otomatik keşif | Başlangıçta açıktır. Uygun bir yerel ajan görevi başarıyla bitince, seçili model tekrarlanabilir bir araç ihtiyacı olup olmadığını değerlendirir. Gerekli görürse yeni bir araç yazar. Arka planda eklenen araçlar sizi bölmeden **Üretilenler** listesine gelir. |
| Araç Ajanı | “Otomatik avda oklarım ne zaman biter?” yazıp **Dene**’ye basın. Önerileri ve son seçimin nasıl yapıldığını görün. Deneme sohbet modelini çalıştırmaz. Bir öneriyi açmak için adına tıklayın. |

### Araç nasıl çağrılır?

1. **Doğrudan eşleşme** ad, takma ad, aritmetik veya desteklenen Türkçe komut kalıbıyla çalışır. Örneğin “13 saniye 24 fps kaç kare?” için iki modele de gerek yoktur. Üretilen aracın adı Kutu Hacmi ise `Kutu Hacmi 25 40 50` yazabilirsiniz. Serbest metin alanında `Aracın adı: metin` biçimi geçerlidir. Birden çok alanı `|` ile ayırın.
2. **Anlam eşleştirmesi** ajan modunda, uygun kısa istekler için bu Mac’teki LM Studio’ya bağlanır. Yalnızca `127.0.0.1:1234/v1/embeddings` ve `text-embedding-bge-m3` kullanılır. İstek ile araç adları, takma adları, kısa açıklamaları ve kullanım örnekleri karşılaştırılır. Araç vektörleri bellekte tutulur. Araç kodu, testler ve sohbet geçmişi eşleştirme isteğine eklenmez. Katalog taraması tamamlandıysa, tek aday açık farkla öndeyse ve komut yapısı doğrulanıyorsa araç sohbet modelinden önce açılır.
3. **Model seçimi** gerekirse en yakın adayları ve sözcük eşleşmelerini mevcut ana ajana sunar. BGE-M3 kapalıysa veya yanıt vermiyorsa adlar, komut kalıpları ve sözcük eşleşmeleri çalışmaya devam eder. Araç Ajanı sekmesindeki BGE-M3 anahtarı yalnızca araç eşleştirmesini etkiler.

### Günlük Türkçe ve araç bakımı

Bir aracın tam adını hatırlamanız gerekmez. **Araç Ajanı → Dene** alanında bir cümlenin nasıl yorumlandığını görebilirsiniz. Paket araçlarında desteklenen birimler, Mutfak araçlarında alan etiketleri ve iki sayısal örnek girdi sırasını belirlemeye yardımcı olur. Araç adı ve sayılar kadar değerlerin cümledeki görevi de önemlidir.

| Örnek | Yerel işlem |
| --- | --- |
| “24 fps ile 13 saniyelik animasyon kaç kare eder?” | Kare Sayısı için önce 13 saniye, sonra 24 fps kullanılır. |
| “İksirin tanesi 12 ağırlık, çantamda 1037 boş yer var, kaç pot alırım?” | Uyumlu iksir aracı kayıtlıysa 86 tam iksir ve 5 birim boşluk bulunur. |
| “Kutu hacmi için yükseklik 50, en 25 ve boy 40 hesapla” | İlgili sayısal araç kayıtlıysa etiketler doğru alanlara bağlanır. |

Net eşleşmeler sohbet modelini ve BGE-M3’ü çağırmadan çalışır. Eksik veya birden fazla araca uyabilecek ifadelerde değerler tahmin edilmez. Yeterince açık olmayan istekler normal sohbet akışına kalabilir.

**Otomatik keşif** açıkken Yörünge başlangıçta ve fırsat buldukça eski, hiç denetlenmemiş veya son denetimi bir haftayı geçmiş Mutfak araçlarını sırayla sınar. Önce Mac üzerindeki kurallar denenir. İksir kapasitesi, kutu adedi ve bazı dikdörtgen hesaplarında güvenilir bir formül ve uyumlu örnekler varsa araç yerel olarak düzeltilebilir. Çözülemeyen sorunlar için kullanılabilir ve yetkilendirilmiş yerel modelden yeni taslak istenebilir. Onaylanan hedefe katalog bilgileri gönderilir. Önceki araç kodu, test dosyaları ve gerçek çalıştırma girdileri otomatik düzeltme isteğine eklenmez.

Bir Mutfak aracında ihtiyaç değiştiğinde adıyla birlikte örneğin “Kutu Adedi aracını geliştir ve negatif değerleri reddet” yazın. Uyumlu güncelleme aynı kimlikte kalır. Alan sırası ve önceki kabul edilmiş testler korunur. Yeni örnekler sonraki denetimlere eklenir. Uygulama farklı adlar, alanlar, işlem ve örnekler üzerinden kopyaları kontrol eder. Kısa görev özetlerinin parmak izleri, aynı isteğin tekrar işlenmesini azaltır. Farklı ifadelerin tamamını tanıma garantisi yoktur. Paketler ve kişisel HTML dosyaları otomatik olarak yeniden yazılmaz.

### Üretim, testler ve yerel kayıt

Araç üretimi için işlev çağrılarını destekleyen bir LM Studio veya Unsloth modeli gerekir. Otomatik keşif yalnızca yetkili yerel ajanı, görev metninden süzülmüş en fazla 16 sözcüğü ve aday araçların ad ve açıklamalarını kullanır. Sayılar, dosya yolları, çok satırlı metinler ve hassas bilgi izleri elenir. Filtre özel adları ve tüm hassas bilgileri tanımayı garanti etmez. Proje dosyaları, görseller ve asistan yanıtları keşfe eklenmez. Yeni bir ana görev arka plandaki keşfi durdurur. Otomatik keşfi Mutfak’ın sol altındaki anahtarla kapatabilirsiniz.

Mutfak internete çıkmaz. Özel ağdaki bir model seçilirse onaylanan hedefe veri gider. Katalog veya keşif izni değişince yeniden onay istenebilir. Keşif sohbetinde bağlam yalnızca aynı model ve adrese ait son Mutfak mesajlarından gelir.

Bir araç 1–6 alandan metin veya sayı alır. Üretilen JavaScript her seferinde ayrı bir `yorunge-factory` sürecinde, süre ve bellek denetimiyle çalışır. Dosya, kabuk, ağ ve proje erişimi yoktur. macOS koruması kurulamazsa çalışmaz. Kayıttan önce modelin iki örneği, tekrar sonuçları, eksik girdiler ve ek sınır değerleri sınanır. Tanınan formüllerde sonuçlar bağımsız beklenen değerlerle de karşılaştırılır. Genel denetim, her türlü hesabın doğruluğunu garanti etmez. Başarısız taslak için bir düzeltme denemesi yapılabilir. **Araçlar → Mutfaktan → Kod ve testler** altında denetim sayısını, örnekleri ve kaynak kodunu görebilirsiniz.

Uygulama araçları ve testleri `~/Library/Application Support/Yörünge/AracMutfagi/tools.json` içinde, en son 240 Mutfak kaydını aynı klasördeki `kitchen.json` içinde tutar. Mutfak sohbetini temizlemek araçları ve otomatik keşif kayıtlarını korur.

## Araçlar

Sol menüden **Araçlar**’ı açın veya **⇧⌘U** tuşlarına basın. İlk kurulumda Hesap Makinesi ve Metin Ölçer dahil 68 araç vardır. Bir aracı çağırmak için komut ezberlemeniz gerekmez. Araçların kendisi internet veya model bağlantısı istemez.

[Tüm araçlar ve her biri için bir sohbet örneği](Araclar/Rehber.md)

| Bölüm | Yeni araç | Öne çıkan işler |
| --- | ---: | --- |
| Oyun | 16 | Drop ihtimali, hedef deneme sayısı, Zelstar paketleri ve NPC Zeny ücreti, vending, Auto Hunt stoku, CRETA koleksiyon ve boşta gelir hesabı |
| Stüdyo ve yapay zekâ | 16 | Ham model ağırlığı, KV önbelleği, token bütçesi ve hız, video boyutu, montaj, kırpma, renk ve kontrast |
| Günlük | 18 | KDV ekleme ve ayırma, zincirleme indirim, adisyon paylaşımı, tarif ölçekleme, tarihler, istatistik ve birimler |
| Yazılım ve metin | 16 | JSON, CSV, Base64, URL bileşenleri, Unix zamanı, satır farkları, Türkçe harf dönüşümü ve kod girintisi |

Yıldızla sık kullandığınız araçları **Favoriler**’e ekleyin. Bir paket aracını sağ tıklayıp **Aracı gizle** ile hem listeden hem de modelin adaylarından çıkarabilirsiniz. **Gizlenenleri geri getir** bu seçimi geri alır. Güncellemede aynı adla bir kişisel kayıt varsa öncelik sizindir.

**Örneği dene** alanları temsili değerlerle doldurur ve sonucu gösterir. Kendi verilerinizi girip **Çalıştır**’a basın. Oyun fiyatlarını, olasılıkları ve ücretleri siz belirlersiniz. Araçlar sunucudan veri çekmez, oyun dosyalarını veya kayıtları değiştirmez. Model belleği ve video boyutu gibi tahminlerde varsayımlar her aracın altında yazılıdır.

| Sohbette yazılan | Nasıl çalışır? |
| --- | --- |
| “1250’nin %18’i kaç?” | Yörünge işlemi Mac’te çözer, 225 sonucunu ve hesap makinesini açar. |
| “Bana metin ölçeri aç” | Ad tanınırsa uygulama doğrudan açılır. |
| “Drop 0,05 2000” | Model çağrısı olmadan %0,05 bağımsız şansla 2000 denemede en az bir eşya düşme olasılığını yaklaşık %63,22 bulur. |
| “KDV 1500 20” | Model çağrısı olmadan %20 eklenmiş toplamı 1.800 TL, %20 dahil tutarın netini 1.250 TL gösterir. |
| “Model belleği 35 4,5” | 35 milyar parametre ve ortalama 4,5 bit için yalnızca ağırlıkları yaklaşık 18,34 GiB hesaplar. |
| “13 saniyelik animasyon 24 fps olursa kaç kare eder?” | Kare Sayısı aracı doğrudan açılır. Yerel sonuç 312 karedir. |
| “Yedi kutuda sekizer kalem var. Toplamı bul.” | Ajan hesap makinesini seçip `7*8` işlemini verebilir. Sonucu yerel hesaplayıcı üretir. |
| “Şu cümlede kaç kelime var? Bugün yeni bir araç yaptım.” | Ajan Metin Ölçer’i seçip yalnızca sayılacak cümleyi iletebilir. |

**Şimşek işareti** çıkan istekler modele gönderilmez ve konuşma geçmişine eklenmez. Matematikte dört işlem, parantez, yüzde ve ondalık virgül desteklenir. Hesap Makinesi adlı tek bir kayıtlı proje varsa önce o klasördeki `hesap_makinesi_pro.html` veya `hesap_makinesi.html` denenir. Dosya okunamadığında yerleşik makine açılır. Kendi hesap makinenizi araç ayarlarında ayrıca seçebilirsiniz.

Yalnızca sayısal alanları olan paket araçları için adın ardından tüm değerleri ekrandaki sırayla ve boşlukla ayırarak yazabilirsiniz. Binlik ayırıcı kullanmayın. Ondalık sayılar için virgül önerilir. Yanlış veya eksik değerleri araç ekranında düzeltebilirsiniz.

**Sohbet modeline kalan seçimler** için araç çağırabilen bir yerel model ve ajan modu gerekir. EVREN, Claude Code, Codex ve doğrudan yerel ajanlarda ilk ana model isteğinde en fazla 32 adayın adı ve açıklaması yer alır. Yakın anlamlı araçlar ve istekle eşleşen sözcükler önceliklidir. Model her istekte doğru aracı seçmeyebilir. Görsel eklenen veya görsel test istenen görevlerde bu seçim devre dışıdır.

Bir işlem için yalnızca bir araç seçilebilir. Doğrulanmış seçimin ardından Yörünge aracı açar. HTML sonucunu yorumlatmak için ikinci bir model çağrısı yapmaz. Model sohbet içinde komut benzeri metin yazarsa bu metin araç çalıştırmaz. Yardımcı ajanlar araç açamaz.

### Kendi aracınızı ekleyin

1. Yörünge’de bir HTML uygulaması oluşturun veya mevcut bir uygulamayı kullanın. Örneğin “Bir metindeki harfleri sayan çevrimdışı bir Yörünge aracı yap. Girdiyi window.yorungeInput üzerinden al, ayrıca elle metin gireyim.” diyebilirsiniz.
2. **Araçlar → Araç ekle** ile dosyayı seçin. Proje önizlemesindeki dosya menüsünden **Araçlara ekle** seçeneğini de kullanabilirsiniz.
3. Aracın adını, ne zaman seçileceğini ve beklediği girdiyi yazın. İsterseniz doğrudan açmak için başka adlar ekleyin. **Kaydet ve aç** ile deneyin. Ayarlardan kaydı değiştirebilir veya kaldırabilirsiniz. Kaydı kaldırmak HTML dosyasını silmez.

HTML uygulaması, sayfa betikleri çalışmadan önce tanımlanan `window.yorungeInput` dizesini okuyabilir. Model en fazla 1024 UTF-8 baytlık tek satır iletir. Girdiyi veri olarak işleyin. Örneğin bir metin alanını doldurun, sonucu sayfada gösterin.

```html
<textarea id="girdi"></textarea>
<output id="sonuc"></output>
<script>
  const alan = document.getElementById("girdi")
  alan.value = window.yorungeInput ?? ""
  function say() {
    document.getElementById("sonuc").textContent = Array.from(alan.value).length
  }
  alan.addEventListener("input", say)
  say()
</script>
```

Çalışan bir örnek için [Metin Ölçer](Projeler/Metin%20Ölçer/index.html) dosyasına bakın. Uygulamalar yerel HTML veya HTM dosyalarından, geçici WebKit oturumunda, ağ erişimi kapalı çalışır. Yerel önizlemenin dosya, içerik ve boyut kuralları geçerlidir. Otomatik çalıştırma kabuk, Python veya macOS uygulamalarını kapsamaz. Kayıtlar bu Mac’te tutulur. Araç listesi proje yollarını ve dosya içeriklerini modele göndermez. Ad veya açıklama eklenince gönderim izni yeniden sorulabilir. Özel verileri bu alanlara yazmayın.

## Güvenli terminal

**Güvenli terminal varsayılan olarak açıktır.** Bir proje klasörü seçtiğinizde ana ajan aşağıdaki salt okunur işlemleri tek tek onay beklemeden yapabilir. Her komutu önce görmek isterseniz mesaj kutusundaki **kalkan menüsü → Güvenli terminal** seçeneğini kapatın. Uygulamayı yeniden açtığınızda tercihiniz korunur. Dosya değişiklikleri ve önizleme testleri için otomatik onay ayrı ayarlanır.

Bu özellik **EVREN · Ajan**, **Claude Code**, **Codex CLI** ve doğrudan **LM Studio** veya **Unsloth** bağlantılı yerel ajanlarda çalışır. Plan ve salt okunur sohbet modlarına terminal yetkisi eklemez.

| Yapılacak işlem | Desteklenen örnekler |
| --- | --- |
| Proje konumunu gösterme | `pwd` |
| Klasör listeleme | `ls`, `ls -la`, `ls -lh src` |
| Dosyayı, ilk satırlarını veya son satırlarını okuma | `cat README.md`, `head README.md`, `tail README.md` |
| Satır veya bayt sayma | `wc -l README.md`, `wc -c README.md` |
| Belirli satırları okuma | `sed -n '1,20p' README.md` |
| Düz metin arama | `grep Kurulum README.md`, `rg Kurulum README.md` |

Yörünge bu işlemleri Mac’inizde kabuk veya ayrı bir komut süreci başlatmadan yapar. Sohbette ilgili işlem satırında **Güvenli okuma** işareti görünür.

- Proje araçlarının (`ProjectTools`) yol ve bağlantı filtreleri geçerlidir. `ls` için `-l`, `-a` ve `-h` kabul edilir. **`ls -la` bile gizli dosyaları göstermez.** Hassas olarak işaretlenen yollar, sembolik bağlantılar ve diske indirilmemiş dosyalar kapsam dışındadır.
- Proje klasöründen başlayan göreli bir yol kullanın. `cat`, `head`, `tail`, `wc` ve `sed` tek dosya okur. `rg` ve `grep -r` bir klasörün içinde de arama yapabilir.
- Yörünge yalnızca görünür, içerik denetiminden geçen ve en fazla 256 KiB boyutundaki UTF-8 metin dosyalarını okur. Komut çıktısı 8 KiB ile sınırlıdır. Büyük klasörlerde arama ve listeleme sonuçları eksik olabilir.

**Elle onay gerekenler** arasında Git komutları, dosyaya yazma, program veya betik çalıştırma, boru (`|`), yönlendirme (`>`), komut zincirleri (`&&`) ve hedefi belirsiz istekler bulunur. Örneğin ajan `head README.md` ile ilk satırları otomatik okuyabilir. `cat README.md | head` için önce tam komutu inceleyip karar verirsiniz.

**Bağlantı izni ayrıdır.** Güvenli terminal internet erişimini açmaz. Elle onaylanan kabuk komutlarında da ağ erişimi kapalıdır. Okuma sonuçları, geçerli gönderim izni kapsamında seçtiğiniz modele iletilebilir. Yerel ağdaki model sunucusu da bu içeriği görebilir. İlk kullanımda veya güvenli okuma tercihi değiştiğinde uygulama bu kapsam için yeniden gönderim izni isteyebilir. Yalnızca paylaşabileceğiniz proje klasörlerini seçin.

## Canlı Atlas

Bir proje klasörü seçin. **Ekip → Ben seçeyim** ile örneğin Mimar ve Yazılım uzmanlarını işaretleyip projeyi incelemelerini isteyin. İlk yardımcı gerçekten çalışmaya başlayınca **Uzman ekibi** içinde hareketler görünür. Otomatik modda model tek başına çalışmayı seçebilir.

- Uzman satırı son işlemin hedefini gösterir. Bir dosya okumasında yol ve varsa başlangıç satırı, bir aramada sorgu ve kapsam, bir listelemede klasör görünür. Uzman satırına tıklayarak geçmişi ve raporu açın. Aynı uzmanın aynı hedefteki tekrarları **×3** gibi tek satırda toplanır. En son çağrı üsttedir.
- **Canlı Atlas** altında klasör seçerek o klasörün dosyalarını ve son işlemleri görün. **Geri** ile haritaya dönün. Altı klasörden büyük görünümlerde büyüteç ve sayfa oklarıyla gezinebilirsiniz. Yanıt tamamlanınca daralan haritayı başlığından yeniden açabilirsiniz.
- Gri bloklarda doğrulanmış bir okuma yoktur. Yeşil başarılı okumayı, turuncu dosya değişikliğini gösterir. Çerçeve uzmanın son hedefini vurgular. Büyük klasörlerde bir blok birkaç dosyayı temsil eder. Klasör listeleme ve arama, eşleşen dosyaları okunmuş saymaz.
- Uzmanlar salt okunur. Ana ajanın dosya oluşturma ve düzenleme adımları ayrı satırda gösterilir. Bekleyen onay, ret ve geri alma ayrı durumlardır. Terminal komutlarından hangi dosyanın değiştiği tahmin edilmez.
- Araç başlangıcı ve sonucu eşleştirilebildiğinde **Okuyor** ve **Okudu** gibi durumlar ayrılır. Bazı EVREN sürümleri hedef veya sonuç bildirmeyebilir. Sonuç eksikse yalnızca istek gösterilir. Bu bilgilerden test veya kod doğruluğu sonucu çıkarılmaz.

Atlas klasör adlarını ve uygun dosya yollarını görev başında bu Mac’te toplar. Bunun için Proje Beyni’nin yerel klasör denetimlerini kullanır. Dosya içeriklerini taramaz, kalıcı dizini açmaz veya güncellemez ve ek model ya da ağ isteği yapmaz. Her klasörde doğrudan içindeki dosyalar sayılır. Gizli, hassas, bağlantılı, diske indirilmemiş veya kapsam dışı dosyalar atlanır. 1.500 dosya, 15.000 girdi, 12 alt klasör düzeyi, dosya başına 256 KiB ve 10 saniye sınırları vardır. Hedefler ve arama metinleri süzülür. Bu filtreler tüm özel bilgileri tanıyamaz. Her yardımcı için en son 128 farklı işlem satırı tutulur. Atlas verileri sohbet arşivine, performans kaydına veya model bağlamına eklenmez. Eski sohbetlerden geriye dönük işlem kaydı üretilmez.

## Proje Beyni ve Kanıt Denetçisi

Sol menüden **Proje Beyni**’ni açın veya **⇧⌘B** tuşlarına basın. Harita ve denetçi bu Mac’te çalışır. Model, internet bağlantısı veya ek kurulum gerekmez.

1. Yerel bir proje klasörü seçip **Haritayı oluştur**’a basın. **Dosya haritası** sekmesinde dosya, tanım veya modül arayın. Bir dosyayı seçerek sürümünü, kullandığı dosyaları ve onu kullananları inceleyin. Bağlantılar kaynak metninden tahmin edilir. Dinamik yüklemeleri ve çalışırken izlenen yolu ayrıca doğrulayın.
2. **Yenile** ile değişiklikleri tarayın. Üstteki sayılara tıklayarak son taramada eklenen, değişen ve kaldırılan dosyaları görün. Değişmeyen dosyalarda önceki dizin kullanılır. Harita açılırken, dizin eklenirken ve haritalı projede denetim yapılırken de tarama yenilenir.
3. **Not ekle** ile bir dosyaya karar, açık sorun, başarısız deneme veya çözüm bağlayın. **Proje notları** sekmesinden klasör için de yazabilirsiniz. Dosyanın içeriği değişirse veya artık dizinde yoksa not işaretlenir. Notları kullanıcı yazar. Bu notlar modele veya denetçiye aktarılmaz.
4. İlk harita o klasörde **Yanıtları denetle** seçeneğini açar. Yerel model yanıtının altında en son denetimin özeti görünür. Bu seçeneği kapatabilirsiniz. Her zaman **Kanıtları denetle** ile bir yanıtı tekrar inceleyebilir veya **Kanıt Denetçisi**’ne bir rapor yapıştırıp **Yerelde denetle**’yi seçebilirsiniz. Harita oluşturmadan da doğrudan dosya atıfları denetlenebilir.

Denetçi `src/main.ts:12–18` ve `src/main.ts#L12-L18` gibi göreli atıfları güncel dosyalarla karşılaştırır. **Eşleşti** bir konumun veya alıntının bulunduğunu gösterir. **Uyarı** yanlış satırı, bulunamayan dosyayı, farklı sürümü veya yok denilen bir adın geçtiği yeri gösterebilir. **Belirsiz** sonuçlarda insan incelemesi gerekir. İlgili bir test dosyasının bulunması testin kapsamını veya sonucunu kanıtlamaz. **Kaynak satırları** o denetimde okunan yeri gösterir. Kopyalanan özette kod parçaları yoktur. Denetçi raporu kaydetmez, bağlantı açmaz ve komut çalıştırmaz. Sohbetin kendi geçmiş ayarları geçerlidir.

### Yerel saklama ve paylaşım

- Dizin ve notlar klasör bazında AES-GCM ile şifrelenir. Anahtar da bu Mac’te `~/Library/Application Support/Yörünge/ProjeBeyni` içinde tutulur. Aynı kullanıcı hesabına erişebilen kişiler anahtara da erişebilir. Dizin dosyaların tam metnini içermez. Çöp kutusu o klasörün dizinini ve notlarını temizler, iki seçeneği kapatır. Kaynak dosyalar korunur.
- **Ajana dizin ekle** başlangıçta kapalıdır. Açarsanız seçili yerel ajan, model ve sunucuya gönderdiğiniz isteklerde en çok sekiz ilgili dosyanın adı, tanımları, sürümü ve bağlantıları eklenebilir. Özel ağdaki Unsloth veya LM Studio sunucusu da bu bilgileri alabilir. İzin klasöre ve seçilen hedefe bağlıdır. Bulut ve plan modlarına bu dizin eklenmez. Ajanların proje dosyalarını okuma ve işlem izinleri ayrıca geçerlidir.
- Harita en fazla 1.500 dosya, 15.000 dizin girdisi, 12 alt klasör düzeyi ve 24 MiB tarar. Dosya başına sınır 256 KiB’dir. Gizli ve hassas yollar, bağlantılar ve diske indirilmemiş dosyalar atlanır. Filtreler her sırrı tanıyamaz. Kısmi taramada görülmeyen dosyalar kaldırılmış sayılmaz.
- Denetim raporun ilk 64 KiB’ını tarar. Satır başına 4 KiB, 48 atıf denemesi, 32 sonuç ve toplam 4 MiB dosya okuma sınırı vardır. Büyük raporları bölerek inceleyin. Kısaltılmış yollar için tam dizinde tek bir eşleşme gerekir.

### İnternet erişimi

Yörünge kendiliğinden GitHub güncellemesi aramaz veya EVREN bulut hesabını ve modellerini sorgulamaz. Çevrimiçi denetimi **Ayarlar → Güncellemeler**’den, bulut sorgusunu **Ayarlar → Bağlantılar → EVREN CLI · Bulut → İnternetten model listesini al** ile başlatın. Buluta her mesaj için ayrıca izin verin. Masaüstündeki yerel EVREN plan işlemi yalnızca kendi yerel aracısına bağlanabilir. Seçtiğiniz özel ağdaki model bağlantısı çalışmaya devam eder. Ayrı çalıştırdığınız programlar ile model sunucusunun kendi ağ trafiği bu ayarların kapsamı dışındadır.

## Zaman Makinesi

Sol menüde **Zaman Makinesi** düğmesini veya **⇧⌘T** kısayolunu kullanın. Bir çalışma klasörü seçin. Örneğin **İlk çalışan menü** adını verip **Sürüm kaydet** düğmesine basın. İlk kayıt o klasör için otomatik kaydı açar. Üstteki anahtarla kapatıp yalnızca elle kaydedebilirsiniz. Aynı yerel klasörü kullanan sohbetler ve modeller ortak geçmişi görür.

### Nasıl kullanılır?

1. Solda tarih ve saate göre bir sürüm seçin. Sağdaki satırlardan birini açarak güncel içerik ile kayıt arasındaki farkı inceleyin. Başka bir düzenleyicide dosya değiştirdiyseniz sağ üstten yenileyin.
2. **Ayrı kopya oluştur** ile proje dışında yerel bir hedef klasör seçin. Yeni alt klasörü Finder’da gösterin veya **Kopyayı aç** ile orada çalışmaya devam edin. Kaynak klasör değişmez. Kopya kayıtlı metinlerden oluşur ve kendi geçmişiyle başlar. Bu işlem Git dalı oluşturmaz.
3. **Bu sürüme dön** ile seçili sürümdeki metinleri geri getirin. Sonradan eklenen dosyalar varsayılan olarak kalır. İsterseniz son kayıtla içerikleri hâlâ aynı olan fazladan dosyaları listedeki kutuyla kaldırabilirsiniz. Hiç kaydedilmemiş veya son kayıttan beri değiştirilmiş fazladan dosyalar korunur.
4. **Kaydet ve dön** önce güncel metinleri **Geri dönüş öncesi** adıyla saklar. İşlemi tersine çevirmek için o kaydı seçin. Onaydan önce proje ya da geçmiş değiştiyse yeniden inceleme gerekir. Her dosya yazılmadan önce tekrar denetlenir. Çok dosyalı işlem yarıda kalırsa Yörünge tamamlanan değişiklikleri geri çevirmeyi dener. Gerekirse kurtarma kaydını kullanın.

### Kapsam ve saklama

- Otomatik kayıt, Yörünge’de ilk dosya değişikliğine veya kabuk komutuna izin verildiğinde ve görev sona erdiğinde klasörü karşılaştırır. Tek dosyalık **Geri al** sonrasında da bakar. İçerik aynıysa yeni otomatik kayıt açmaz. Başka uygulamalardaki işlemleri arka planda izlemez. **Görev sonrası** etiketi testlerin geçtiği anlamına gelmez.
- Bu özellik yalnızca yerel disklerde çalışır. Arşiv ve anahtarı bu Mac’te `Application Support/Yörünge/ZamanMakinesi` içinde tutulur. Arşiv AES-GCM ile şifrelenir. Zaman Makinesi sürümleri modele göndermez ve ağ isteği yapmaz. Aynı Mac hesabına erişebilen kişiler anahtara da erişebilir.
- Kapsam Yörünge’nin dosya araçlarının kabul ettiği, kullanıcıya ait yazılabilir UTF-8 metinleridir. Dosya başına 256 KiB, sürüm başına 1.500 dosya ve 16 MiB sınırı vardır. Tarama en fazla 16 alt klasör düzeyini ve 15.000 dizin girdisini kapsar. Sınır aşılırsa kayıt durur. Gizli veya hassas yollar, bağlantılar, derleme dizinleri, ikili dosyalar ve uygun olmayan içerikler atlanır. Hassas veri filtreleri tüm sırları tanıyamaz.
- Görsel, ses, veritabanı, Git geçmişi, boş klasörler ve dosya izinleri kayda dahil değildir. Yeni oluşturulan dosyalara çalıştırma izni verilmez. Kopyayı çalıştırmak için eksik kaynakları ayrıca sağlamanız gerekebilir. Tüm proje için ayrı bir yedek tutun.
- Aynı içerik arşivde bir kez saklanır. Klasör başına 40 sürüm ve 32 MiB benzersiz içerik sınırı vardır. Alan gerektiğinde en eski otomatik kayıtlar kaldırılır. Elle kaydedilenler korunur. Kurtarma kaydı ve geri dönülen sürüm birlikte sığmıyorsa dosyalar değişmez.
- Kayıtlar uygulama kapanınca ve sohbet silinince kalır. Klasör taşınır, yeniden adlandırılır veya yeniden oluşturulursa geçmiş farklı olabilir. Çöp kutusu seçilen sürümü kaldırır. **Geçmişi temizle** yalnızca açık klasörün geçmişini temizler ve otomatik kaydı kapatır.
- Tek dosyalık **Geri al** oturuma özeldir. Sürüme dönüş bu klasörün eski tek dosya geri alma kayıtlarını, açık önizlemesini ve görev devam notlarını sıfırlar. Sohbet geçmişini veya beceri kütüphanesini geçmiş bir tarihe döndürmez.

## 0.25.1 · Uzun ajan görevleri

EVREN · Ajan, Claude Code, Codex CLI ve doğrudan yerel ajanlarda Yörünge artık toplam model turu sayısına göre görevi sonlandırmaz. Araç kullanan yardımcıların eski tur kotaları da kaldırıldı. Ekrandaki tur sayısı ilerlemeyi gösterir. Düşünme düzeyini değiştirmeniz gerekmez.

- Model son yanıtını verdiğinde görev sona erer. Gereksiz tekrara girerse **Durdur** ile kesebilirsiniz. Görevin uzaması dosya, komut veya önizleme izinlerini genişletmez.
- Kurulu EVREN CLI tek bir süreç için sonlu bir tur sayısı ister. Yörünge son isteği oturum aktarımına ayırır. Önceki araç sonuçlarını bellekte korur, aynı görevi yeni EVREN sürecinde sürdürür. Bu geçişte modele fazladan istek göndermez ve önceki araçları yeniden çalıştırmaz.
- Bağlam kapasitesi, tek yanıtın çıktı sınırı, ileti boyutu, bağlantı zaman aşımı ve CLI programlarının kendi kısıtları geçerlidir. Yardımcı sayısı, eşzamanlı çalışma ve görsel test sınırları korunur. Salt okunur sohbet ve plan modları değişmedi.
- Önceki sürümde durmuş bir görev için aynı sohbette **Devam et** düğmesiyle taslağı oluşturup gönderin. Geçmiş onaylar otomatik olarak yeniden kullanılmaz.

## 0.25 · Beceri kütüphanesi ve Muşmula denetimi

Sol menüden **Beceri kütüphanesi** düğmesini veya **⇧⌘K** kısayolunu kullanın. Unsloth bağlantısında **EVREN · Ajan**, **Claude Code** ve **Codex CLI** aynı proje, çalışma klasörü, sunucu ve model için tek kütüphane kullanır. Ajanı veya sohbeti değiştirebilirsiniz. Sohbet geçmişi açık olmalıdır.

### Hazır beceriler

Bir proje veya çalışma klasörü açın. **⇧⌘K → Hazır beceriler** yolunu izleyin. Başlığı açarak adımları ve kontrol ölçütünü okuyun. İstediğiniz kartları işaretleyip **Seçilenleri etkinleştir** düğmesine basın. **Tümünü seç** yalnızca bu kapsamda henüz kayıtlı olmayan başlıkları seçer. Duraklatılmış kartlar ve aynı adlı yöntemler korunur.

Paket [15 Türkçe kart](Yetenek/HazirBeceriler.json) içerir. Her grupta beş yöntem bulunur.

| Kaynak | Konular |
| --- | --- |
| [Superpowers](https://github.com/obra/superpowers/tree/main/skills) | Planlama, kök neden analizi, test güdümlü geliştirme, kod inceleme, sonuç doğrulama |
| [SwiftUI Expert](https://github.com/AvdLee/SwiftUI-Agent-Skill/tree/main/skills/swiftui-expert-skill) | Durum yönetimi, satır kimliği, dar pencere düzeni, kaydırma performansı, kayıt düzenleme |
| [Web Quality Skills](https://github.com/addyosmani/web-quality-skills/tree/main/skills) | Klavye erişimi, form hataları, sayfa kayması, ilk açılış, tıklama gecikmesi |

Kartlar uygulama paketinden çevrimdışı okunur. Kaynakların [MIT lisansları](Yetenek/LICENSES.txt) pakete dahildir. Genel bir SKILL.md okuyucusu veya dış betik kurulumu yoktur. Seçilen kartlar 200 kayıt sınırına dahildir. Etkinleştirme bağımsız test sayılmaz. Kart sıfır doğrulamayla başlar ve ancak bir görevde test ve denetimden geçince Muşmula yorumu alır. **Becerileri kullan** kapalıysa etkin kartlar da modele iletilmez.

### Projede öğrenilen beceriler

Bir beceri, benzer bir işte kullanılacak kısa bir yöntemdir. Kartında ne zaman işe yarayacağını, adımlarını, sonucu nasıl sınayacağınızı ve Muşmula’nın değerlendirmesini görebilirsiniz. Yörünge model ağırlıklarını değiştirmez. Beceri dosya, terminal veya test izni vermez ve çalıştırılabilir kod içermez.

| Öğrenme modu | Ne zaman öneri hazırlanır? | Kim etkinleştirir? |
| --- | --- | --- |
| Manuel | Uygun son yanıtta **İşe yaradı · Beceri çıkar** seçildiğinde | Siz |
| Dengeli · varsayılan | Başarılı bir önizleme testinden veya açık geri bildiriminizden sonra | Siz |
| Otomatik | Dengeli ile aynı | İki ayrı görevde aynı yöntem testten ve Muşmula denetiminden geçtiğinde Yörünge. Daha önce kendiniz de etkinleştirebilirsiniz. |

**İlk deneme için** bir projede küçük bir HTML sayfası açın. Örneğin düğmeye basılınca yazının değişmesini isteyin. Ajandan sayfayı önizlemede sınamasını, düğmeye tıklayıp beklenen yazının göründüğünü kontrol etmesini ve uyguladığı yöntemi kısaca açıklamasını isteyin. Öneri oluşursa **Bu projede etkinleştir** düğmesine basın. Aynı projede farklı bir CLI ile yeni sohbet başlatıp benzer bir görev verin. Eşleşirse yanıtta **Beceri** satırı görünür.

### Denetim ve tekrar kullanım

- Yörünge yalnızca bu sürümle yapılan yeni görevleri değerlendirir. Geçmiş sohbetleri topluca taramaz. Test kanıtı için sağ paneldeki adımların tamamlanması gerekir. Metin testinde beklenen metin doğrulanmalı, görsel testte görsel denetim de geçmelidir. Sayfanın içeriği inceleme boyunca aynı kalmalıdır.
- Otomatik öğrenme, işlem yapılan tek HTML sayfasını son değişiklikten sonra sınayan veya mevcut bir sayfayı doğrulayan görevleri kapsar. Yarım kalan, reddedilen, hata veren veya terminal komutu içeren işler elenir. **İşe yaradı** geri bildirimi kendi başına başarılı test sayılmaz.
- Yeni bir öneri için seçili Unsloth modeli kısa bir yöntem çıkarır. Muşmula aynı modeli araçsız, ayrı bir istekte kullanarak yöntemi görevle karşılaştırır. Mevcut bir beceri için yöntem yeniden denetlenir. Belirsiz, uygun bulunmayan veya biçimi doğrulanamayan yanıtlar kaydedilmez. İki çağrı aynı modelin hatalarını paylaşabilir.
- **Becerileri kullan** açıkken bu Mac’te BGE-M3 ile en fazla bir etkin yöntem seçilir. Gerekirse sözcük eşleşmesine başvurulur. İlgili not, güncel isteğe öneri olarak eklenir. Kullanım sayısı notun sunulduğu görevleri, doğrulanan kullanım sayısı ise ayrıca testten ve denetimden geçenleri gösterir.
- Yöntemi duraklatabilir, silebilir veya yeniden etkinleştirebilirsiniz. Öğrenme ve kullanma ayarları birbirinden bağımsızdır. Yeni istek, proje değişikliği veya **Durdur** bekleyen incelemeyi iptal eder. Bir düzenlemeyi Yörünge’de geri aldığınızda açık kütüphanedeki dayanağı geri çekilir. İlk kaynağı geri alınan beceri kaldırılır. Otomatik etkinleşmiş bir beceri iki doğrulamanın altına düşerse yeniden öneri olur.

### Gizlilik ve konum

Gönderim izni yeni veri kapsamı için tekrar sorulabilir. İncelemeye isteğin ve yanıtın kısa bölümleri, araç ve test eylemlerinin adları, test türü ve varsa yöntem iletilir. Dosya içeriği, terminal çıktısı veya görüntüler beceri denetimine ayrıca eklenmez. Hassas veri filtreleri her özel bilgiyi tanıyamayabilir. Öğrenme için ek istek yapılmasını istemiyorsanız **Manuel** seçin ve geri bildirim göndermeyin. Mevcut notların paylaşılmasını da kapatmak için **Becerileri kullan** seçeneğini kapatın.

Kütüphane telemetriden ve sohbet arşivinden ayrıdır. Varsayılan konum bu Mac’teki `Application Support/Yörünge/Beceriler` klasörüdür. Alttaki konum menüsünden yerel bir klasör veya Finder’a bağlı bir NAS paylaşımı seçebilirsiniz. Yörünge, seçilen konumda `Yorunge-Beceriler` alt klasörünü kullanır. Her konumun kayıtları ve ayarları ayrıdır. Eski dosya taşınmaz. Seçili konum doğrulanamazsa öğrenme ve tekrar kullanım durur.

En fazla 200 beceri saklanır. Şifreli kayıtta yöntem, denetim yorumu, araç adları, kaynak CLI, sayaçlar ve doğrulama kimliklerinin özetleri bulunur. Şifreleme anahtarı ve kayıt doğrulama bilgisi bu Mac’te kalır. NAS’taki dosya tek başına başka bir bilgisayarda açılamaz. Sohbetleri silmek kütüphaneyi temizlemez. Tüm kayıtları silmek için kütüphanenin sağ altındaki çöp kutusunu kullanın.

## 0.24 · Üç CLI, ortak Yörünge araçları

**Ayarlar → Bağlantılar → Unsloth** bölümünde yerel modelinizi seçin. Mesaj kutusunun altındaki çalışma modu düğmesinden ajanı değiştirin. Seçim sohbetle birlikte saklanır. CLI bulunamazsa **Yenile** ile kurulumu kontrol edin. Uygulama kendiliğinden başka bir ajana veya bulut modeline geçmez.

| Seçim | Görevi kim yürütüyor? | Uzmanlar nasıl çalışıyor? |
| --- | --- | --- |
| EVREN · Ajan | Varsayılan EVREN CLI oturumu | EVREN’in yerleşik `task / explore` yardımcıları |
| Claude Code | `claude --bare --print` ile Messages döngüsü | Her uzman ayrı, salt okunur Claude Code oturumu açar. |
| Codex CLI | `codex exec` ile Responses döngüsü | Her uzman ayrı, salt okunur Codex CLI oturumu açar. |

Üçünde de yanıtı seçtiğiniz Unsloth modeli üretir. CLI, modelin istediği araçları çağırır, sonuçları toplar ve sonraki turu başlatır. Yörünge yalnızca uygulamanın sunduğu araçlara izin verir. Claude Code ve Codex CLI için uzmanları Yörünge’nin MCP aracı başlatır. Bu iki programın yerleşik yardımcı ajanları, serbest kabuk erişimi ve kişisel eklentileri kapalıdır. **EVREN · Plan** ile salt okunur çalışma ve **Yörünge · Ajan** ile doğrudan model bağlantısı da duruyor.

### Üç ajan modunda ortak özellikler

- Projeler, sohbet araması, profil, BGE-M3 ile otomatik hatırlama, görev hafızası, bağlam göstergesi ve sıkıştırma.
- Model destekliyorsa görsel ekleme ve düşünme düzeyi seçimi. Görseller yerel bağlantı üzerinden ana modele eklenir. CLI ile uzmanlar görsel dosyasını almaz.
- Canlı plan, uzman seçimi, karşılıklı inceleme, değişiklik sonrası doğrulama, sağ panelde çevrimdışı HTML testleri, görsel test ve Muşmula yorumu.
- Dosya ve komut önerileri, [Güvenli terminal](#güvenli-terminal), görev kapsamlı izinler, isteğe bağlı kontrolcü, uygun dosya işlemlerinde geri alma ve seçilen klasörde yerel telemetri.

**Denemek için** bir proje klasörü seçin. **Ekip** bölümünde Yazılım ve Test uzmanlarını seçip karşılıklı incelemeyi açın. Her iki uzmandan aynı dosyayı incelemelerini, önerilerini karşılaştırmalarını ve dosyayı değiştirmeden sonucu özetlemelerini isteyin. Uygulamada her uzmanın raporunu ve incelemeyi ayrı satırlardan açabilirsiniz.

### Oturumlar ve izinler

Claude Code ve Codex CLI her istekte geçici bir çalışma dizininde çalışır. CLI yalnızca kendi yerel bağlantısına erişebilir. Gerçek API anahtarı Yörünge’nin Unsloth yardımcısında kalır. CLI güncel metni, varsa bu metne eklenen anıları ve kendi çağırdığı araçların sonuçlarını alır. Yörünge geçmiş iletileri rollerini koruyarak modele ekler. Proje dosyalarını Yörünge’nin sınırlı okuma araçları açar. Ana modelin çağrısıyla eşleşmeyen, tekrarlanan veya başka bir oturuma ait araç isteği uygulanmaz.

İlk kullanımda Claude Code ve Codex CLI için bağlantı iznini yeniden görebilirsiniz. Kaydedilen izin, CLI ve sürümüne, sunucuya, modele, proje klasörüne ve paylaşım kapsamına bağlıdır. CLI değiştirildiğinde dosya ve testler için otomatik onay sıfırlanır. Güvenli terminal tercihiniz korunur. Bir işlemi reddettiğinizde devam eden gruptaki yeni işlemler uygulanmaz. Sonraki sohbet turuna bekleyen onay taşınmaz. Kendi Claude veya Codex hesabınızın yapılandırması değiştirilmez.

Ana görev başına en fazla dört yardımcı çağrısı vardır. Aynı turda birlikte istenen iki bağımsız uzman paralel başlayabilir. Model sunucusu hesaplamaları sıraya alabilir. İnceleme sonuçları ve modelin plana yazdığı durumlar tamamlanmış bir testin yerine geçmez.

**Kurulum** · Codex için ChatGPT uygulamasındaki CLI veya standart dizinlerdeki Apple Silicon çalıştırılabilir dosyası aranır. Claude Code için Yörünge’nin Application Support içindeki `CLI/claude` dosyası ve standart kurulum dizinleri kontrol edilir. Yalnızca betikten oluşan başlatıcılar desteklenmez. EVREN’in mevcut sürüm denetimi ve güncelleme işlevi EVREN’e özeldir. Diğer iki CLI kendi kurulumlarıyla güncellenir.

Bağlantı ayrıntıları için [Codex MCP belgelerine](https://developers.openai.com/codex/mcp/) ve [Claude Code MCP kılavuzuna](https://code.claude.com/docs/en/mcp) bakabilirsiniz.

## 0.22 · Ajan performansı ve yerel telemetri merkezi

Sol menüdeki **Ajan performansı** düğmesiyle veya **⇧⌘L** ile merkezi açın. Görev sürerken bu pencereyi açık tutup ana penceredeki onayları yanıtlayabilirsiniz. İlk konum seçilene kadar ölçüm kaydedilmez. Seçimden önceki sohbetler taranmaz.

### Ölçümleri nereye kaydedebilirim?

- **Klasör seç…** ile bu Mac’teki bir klasörü veya Finder’a bağlı bir SMB paylaşımını seçin. NAS kullanıyorsanız önce Finder’da **⌘K** ile kendi paylaşımınıza bağlanın. Yörünge, seçtiğiniz klasörde `Yorunge-Telemetri` alt klasörünü oluşturur. Her macOS kullanıcı profili için rastgele adlandırılan ayrı bir JSON dosyası kullanılır. Dosyalar şifrelenmez. Paylaşım izinlerini NAS yöneticisi belirler.
- **Bu Mac’te sakla** ile uygulamanın yerel `Application Support/Yörünge/Performans` klasörünü kullanın. Konum tercihi bu Mac’te kalır. Paylaşım parolası Yörünge’ye girilmez.
- Konumu alttaki menüden değiştirebilirsiniz. Önceki klasördeki veriler yerinde kalır. Her konumun kayıt anahtarı ayrıdır. Klasör erişilemezse kayıt durur. Bağlantıyı kurup **Yeniden dene** düğmesine basın. Başka konuma otomatik yazılmaz. Bağlantı kesintisinde veya yazma bitmeden uygulamayı kapatırsanız son ölçüm eksik kalabilir.
- Etkin konumda son 30 günden en fazla 500 görev tutulur. Eski kayıtlar dosya açıldığında, yeni kayıt eklendiğinde ve panel açıkken ayıklanır. Üstteki anahtar kaydı duraklatır. Duraklatma, konum değiştirme veya temizleme sırasında devam eden görev sonradan kaydedilmez. Çöp kutusu onayla birlikte bu konumdaki kullanıcı dosyasını boşaltır. Sohbetler ve diğer konumlar korunur.

### Ölçümler nasıl okunur?

**Özet**, **Uzmanlar**, **Araçlar** ve **Görevler** sekmelerini çalışma moduna ve son 24 saat, 7 gün veya 30 güne göre süzebilirsiniz. Bir çubuğun üzerine gelerek son 24 görevde çalışma süresini ve elle onay bekleme süresini görebilirsiniz. Görev satırları açıldığında ayrıntılar görünür. Paylaş düğmesi, filtrelenmiş görevleri satır başına bir görev olacak şekilde CSV olarak kaydeder.

| Gösterge | Kapsam |
| --- | --- |
| Görev süresi | Çalıştırıcının başlamasından yanıtın sonuna kadar geçen süredir. Ön hazırlık ve hafıza araması hariçtir. Paralel uzmanların süreleri toplam süreye tekrar eklenmez. |
| İlk metin | Görünür yanıtın ilk metnine kadar geçen sürelerin medyanıdır. |
| Çıktı hızı | Çıktı tokenı bildirilen görevlerde toplam token sayısı, o görevlerin toplam süresine bölünür. Araçlar ve onay beklemeleri de bu süreye dahildir. |
| Uzmanlar ve araçlar | Uzman raporları, karşılıklı incelemeler, okuma girişimleri ve ana ajanın araç sonuçları ayrı gösterilir. Süre bildirilmeyen çağrılar ortalamaya katılmaz. |
| Tamamlandı | Çalıştırıcı yanıtı hatasız bitirdi. Üretilen kodun doğruluğu ayrıca test edilmelidir. İstek, yeniden deneme ve sıkıştırma sayıları çalıştırıcının bildirdiği olaylarla sınırlıdır. |

Telemetri dosyasında bitiş dakikası, rastgele bir ölçüm kimliği, çalışma ve düşünme modu, süreler, sonuçlar, uzman rolleri, araç türleri ve sayılar yer alır. Mesaj metni, görsel, kod, komut, dosya yolu, sohbet kimliği, erişim anahtarı, model adı veya sunucu adresi içermez. CSV’ye ölçüm kimliği de yazılmaz.

## 0.21 · Karşılıklı inceleme ve kod düzeltme

**Ekip · Oto → Karşılıklı inceleme** seçeneği varsayılan olarak açıktır. Tercihiniz o sohbet için kaydedilir. Otomatik modda Qwen, görevi tek başına yürütebilir veya uzman çağırabilir. Belirli iki uzmanla çalışmak için **Ben seçeyim** sekmesinden iki kart seçip **Bu sohbet için uygula** düğmesine basın. Tek ajan modunda veya tek uzmanla karşılıklı inceleme yapılmaz.

**Örnek istek** · Proje klasörünü seçin, ardından Yazılım ve Test uzmanlarını işaretleyin.

> Puanım 7 iken 3 puan eklenince 4 oluyor, 10 olmalı. score.js dosyasında hatayı iki uzmanla incele ve yalnızca bu hatayı düzelt. Terminal kullanma. Sonucu kısaca açıkla.

1. İki farklı uzman rapor verdiğinde Yörünge, seçilen CLI üzerinden iki yeni salt okunur inceleme başlatır. İnceleyen uzman kendi rolüyle, ayrı bir bağlamda diğer uzmanın raporundan en fazla 2.000 karakter alır. Klasör seçilmişse güncel proje kopyasına bakabilir. İnceleme için kullanılan iki çağrı ek süre ve model kapasitesi gerektirir.
2. **Karşılıklı inceleme** satırında ok soldaki uzmanın sağdakinin raporunu incelediğini gösterir. **Bulgu var**, **Uygun buldu** ve **Kanıt yetersiz** uzmanın görüşünü belirtir. Satıra tıklayarak ayrıntıları görebilirsiniz. Bir rapor eksikse, hassas bilgi nedeniyle gizlenmişse veya tur hakkı kalmamışsa iki taraflı inceleme tamamlanmış olarak gösterilmez. Biçimi bozuk bir görüş için aynı uzmandan bir kez araçsız yanıt istenir.
3. Qwen’den bulguları karşılaştırması, kendi yazdığı kod dahil güncel kodu denetlemesi ve kullanıcı düzeltme istediğinde doğruladığı hata için küçük bir `edit_file` değişikliği önermesi istenir. Yalnızca görüş istiyorsanız bunu mesajda belirtin. Değişiklikler mevcut onay ve geri alma kurallarına tabidir. Uzmanların görüşleri işlem izni sağlamaz.
4. Yörünge, başarılı düzenlemeden sonra değişen dosyaları ayrı turda yeniden okumasını Qwen’e hatırlatır. Yeniden okuma göstergesi için düzenlenen her dosyada başarılı bir okuma olayı gerekir. Çalışma zamanı testlerinin durumunu önizleme veya terminal sonuçlarından ayrıca kontrol edin.

İnceleme istek başına en fazla bir tur yapılır. İki rol aynı yerel Unsloth modelini kullanır ve aynı noktaları gözden kaçırabilir. Ekip tercihi kalıcıdır. Ham raporlar, görüşler ve geçici aşamalar sohbet arşivine kaydedilmez. Qwen’in son yanıtındaki özet normal sohbet kaydına dahildir.

## 0.20 · Uzmanlar ve görev dağıtımı

Unsloth bağlantısında üç CLI ajanından birini seçin. Mesaj alanındaki **Ekip · Oto** düğmesine tıklayın. Pencere daraldığında aynı ayarı iki kişi simgesinden açabilirsiniz.

| Mod | Nasıl çalışır? |
| --- | --- |
| Otomatik | Varsayılan seçimdir. İsteği yazdıktan sonra ekip panelini açarak önerilen uzmanları görebilirsiniz. Qwen gerekirse uzman çağırır, farklı bir rol seçebilir veya tek başına yanıtlayabilir. |
| Ben seçeyim | Bir ya da iki karta tıklayın, ardından **Bu sohbet için uygula** düğmesine basın. Qwen’e seçtiğiniz rolleri çağırması söylenir. İki uzman isterseniz aynı turda ayrı görevler vermesi istenir. |
| Tek ajan | Yardımcı çağıran `task` aracı o istekte modele sunulmaz. Ana ajanın proje ve onay ayarları geçerliliğini korur. |

Seçim bu sohbete aittir. Yeni sohbetler otomatik modda açılır. “Yardımcı ajan kullanma” gibi açık bir kısıtlama algılandığında mevcut tercih korunur ve o görevde yardımcı aracı kapatılır. Doğal dilde her ifade tanınmayabilir. Yardımcı istemiyorsanız **Tek ajan** ayarını kullanın.

### Hangi uzman hangi işe bakar?

| Uzman | İncelediği konu |
| --- | --- |
| Mimar | Proje yapısı, bağımlılıklar, veri akışı ve çalışma sırası |
| Yazılım | Kodun izlediği yol, küçük düzeltmeler ve çağrılara etkisi |
| Arayüz | Ekran düzeni, etkileşim, erişilebilirlik ve dar ekranlar |
| Oyun | Oyun döngüsü, denge, kontroller ve puanlama |
| Test | Sınır durumları, tekrar üretme adımları ve beklenen sonuçlar |
| Performans | Kare süresi, bellek maliyeti, darboğazlar ve ölçüm önerileri |

**Örnek istek**

> Oyunda animasyon sayısı artınca FPS düşüyor. İki uzmanı paralel çağır. Olası performans sorunlarını ve bunları sınayacak bir test senaryosunu öner. Ölçmediğin değerleri sonuç gibi sunma. Dosya değiştirme, terminal kullanma.

### Görev sırasında

**Uzman ekibi** kartındaki bilgi simgesi seçimin kaynağını gösterir. Öneri, uzmanın çalıştığını kanıtlamaz. Yörünge her uzman satırını gerçek alt görevin başlatma olayından üretir. Satıra tıklayarak alt görevi, okuma araçlarını ve gelen raporu inceleyebilirsiniz. Başlamayan veya rapor vermeyen bir uzman, hazır rapor sayısına eklenmez. Süreler CLI tarafından bildirildiğinde görünür.

- Yerel öneri, güncel kullanıcı mesajındaki Türkçe ve İngilizce ifadelerle ve klasör seçimiyle hesaplanır. Bu adım için ek model çağrısı yapılmaz. Eski sohbetler, BGE-M3 alıntıları, proje metinleri ve kontrolcü düzenlemesi yerel seçime girdi olmaz. Qwen normal görev bağlamını görmeye devam eder.
- Yörünge rolü ve çalışma sınırlarını tanımlar. Qwen alt görevleri ve açıklamalarını oluşturur. Kurulu EVREN CLI kendi `task` aracı ve `explore` yardımcılarıyla, aynı Unsloth modeli üzerinde çalışır. Yörünge mevcut dört yardımcı sınırını korur. Bir turda en fazla iki yardımcı çağrılabilir. Karşılıklı inceleme açıkken iki çağrı ilk raporlar, iki çağrı karşılıklı inceleme için ayrılır. Kapalıyken otomatik modda istek boyunca en fazla dört farklı uzman çağrılabilir. Sunucu istekleri sıraya alabilir.
- Uzmanlar metni ve seçili projenin filtrelenmiş kopyasını inceleyebilir. Görsellere erişemez, dosya değiştiremez, terminal veya önizleme testi çalıştıramaz, başka ajan çağıramazlar. Test uzmanı senaryo önerir. Gerçek önizleme testi ve Muşmula denetimi ayrı görünür. Raporlar işlem izni oluşturmaz.
- Bir uzman metin olarak araç çağrısı döndürürse bu metin çalıştırılmaz. Yörünge araçları kaldırıp aynı uzmandan bir kez daha metin ister. Yanıt yine boşsa veya araç çağrısı içeriyorsa rapor eksik sayılır. Biçim denetimi rapordaki iddiaların doğruluğunu garanti etmez.
- Sohbet kaydı açıkken ekip tercihi yerel arşivde saklanır. Ham uzman raporları ve araç ayrıntıları kalıcı arşive yazılmaz. Ana yanıt ve görev notu olağan hafıza ayarlarına tabidir.

## 0.19 · Otomatik bağlam sıkıştırma ve görev hafızası

Unsloth bağlantısında üç CLI ajanından birini seçin. Mesaj alanının sağındaki token halkasına tıklayın. Varsayılan olarak açık olan **Otomatik sıkıştırma** ayarı her sohbet için ayrıdır.

- **Bağlam** son ana model turunun ölçümünü, yeni istek için tahmini girdiyi ve düşünme düzeyine göre ayrılan yanıt payını gösterir. Taslak, profil ve görseller seçimi etkiler. Sonradan gelen arama sonuçları ve kontrolcü ekleri gönderim sırasında yeniden hesaplanır.
- **Özet** hangi eski soru ve yanıtlardan alıntı seçildiğini gösterir. Tam iletiler sohbet geçmişinde kalır. Sıkıştırma ve görev notu oluşturma için ayrı bir model çağrısı yapılmaz.
- **Görev notu** o sohbetteki son uygun görevin hedefini, varsa ek istekleri, açık adımları, modelin tamamlandığını bildirdiği adımları, değişen dosyaları ve son test durumunu gösterir. Bunlar geçmiş kayıtlardır. Bir plan işareti çalıştırılmış bir testin kanıtı sayılamaz.

### Kaldığınız yerden devam etmek

1. Yarım kalan görevin bulunduğu sohbeti açın. Uygulama yeniden başlatılmış olsa da aynı sohbeti kullanın.
2. Görev kartında **Devam et** düğmesine basın veya mesajınıza **Devam et** ya da **Kaldığımız yerden devam et** diye başlayın. Düğme yalnızca boş mesaj kutusuna düzenlenebilir bir taslak koyar. Önceki görselleri gerekiyorsa tekrar ekleyin.
3. Önce hedefi ve kısıtları gözden geçirin, ardından gönderin. Seçilen CLI yeni bir istek başlatır. Başka bir konuda soru sorduğunuzda görev notu ayrıca eklenmez. Dosya ve testlerin güncel durumunu tekrar kontrol etmek gerekir.

Not, aynı sohbet kimliği, proje, çalışma klasörü, Unsloth sunucusu ve modele bağlıdır. Eski onaylar, komutlar, terminal çıktıları, araçların ham yanıtları ve görüntüler nottan geri yüklenmez. Yarım kalan süreç veya bekleyen araç çağrısı otomatik başlatılmaz. Kritik bir bilgi eksikse modele kullanıcıya sorması hatırlatılır. Bir görevi **geri alma** işlemi eski durumu geçersiz kıldığı için notu temizler.

### Hangi bilgiler taşınır?

- Konuşma penceresi en fazla sekiz başarılı soru ve yanıt çiftini toplam 22.000 karaktere kadar tam taşır. Yer daraldıkça bu sayı azalabilir. Daha önceki uygun turların başından ve sonundan seçilen alıntılar, güvenilmeyen geçmiş verisi olarak en fazla 4.096 UTF-8 baytlık bir özete girer. Seçim, önceki özetler yerine özgün iletilere döner. İlk amaç, kararlar ve sonuçlar önceliklidir. Her ayrıntının korunacağı garanti edilmez.
- Ana modele giden istekte yer azaldığında Yörünge önce eski araç çağrılarını ve sonuçlarını birlikte kısaltır. Güncel istek, sistem iletileri, görseller ve en son araç grubu korunur. Özetteki araç kayıtları çalıştırılmaz. Gerektiğinde yanıt üst sınırı azalır. Korunan içerik sığmazsa istek açıklamayla durur.
- Girdi hesabı yerel bir tahmindir. Etkin kapasite bulunamazsa sohbet seçimi 32.768 tokenlık tahmini bütçe kullanır. Araç geçmişi için modelin bildirdiği kapasite, bu sohbet için girdiğiniz değer veya son ölçüm gerekir. Bu durumda **Bağlam** sekmesinden sunucudaki değeri girin.
- Görev başına en fazla 1.200 bayt hedef, son iki ek istek, 12 açık ve 8 tamamlandığı bildirilen adım ile değişen son 8 dosyanın göreli yolu tutulur. Çok uzun metinler kısalabilir. Anahtar, gizli bilgi veya talimatları geçersiz kılma girişimi gibi görünen parçalar atlanabilir. Filtre tüm hassas bilgileri tanıyamaz. Aktif görev sırasında arşiv belirli aralıklarla güncellenir. Ani kapanmada son birkaç saniye kaybolabilir.
- **Notu unut** yalnızca görev notunu siler. **Otomatik sıkıştırma** kapatıldığında o sohbetin görev notu da temizlenir ve önceki kısa konuşma penceresi kullanılır. Mevcut mesajlar silinmez. **Profil ve hafıza → Sohbetleri hatırla** kapatıldığında kalıcı not ve eski sohbet özeti devre dışı kalır. Açık görev içinde araç çıktıları yine kısaltılabilir.
- BGE-M3 ile başka konuşmalardan ilgili kısımları getiren **Qwen hafızası** ayrı bir ayardır. Yeni sohbet içi özet kapsamı, Unsloth gönderim izninde ayrı tutulur. Yeni kapsam için bir kez daha izin istenebilir.

## Görseller, düşünme düzeyi ve bağlam

Bu kontroller Unsloth bağlantısında bir CLI ajanı seçiliyken mesaj kutusunda görünür. Yörünge, bağlı modelin görsel desteği, düşünme seçenekleri ve etkin bağlam kapasitesi için Unsloth model listesini okur. Taslağınız bu sorguya eklenmez.

### Görsel eklemek

**Görsel ekle** (⇧⌘I) ile dosya seçin, görselleri mesaj kutusuna bırakın veya mesaj alanında ⌘V ile yapıştırın. Bir mesaja en fazla üç görsel eklenebilir. Birden fazla görsel, soldan sağa numaralandırılarak modele iletilir. Küçük resme tıklayarak büyütün, çarpı ile kaldırın. Metin yazmadan gönderirseniz Qwen’den görseli Türkçe açıklaması istenir.

- JPEG, PNG, HEIC/HEIF, WebP ve TIFF biçimindeki tek kareli yerel dosyalar desteklenir. Girdi sınırı dosya başına 64 MiB. Yörünge yönü düzeltir ve orijinal dosya adı ile konum gibi üst verileri taşımadan yeni bir JPEG üretir. Uzun kenar en fazla 1.600 piksel, dosya en fazla 1,5 MiB olur. Çok küçük yazılar için ilgili bölümü kırpmak yararlı olabilir.
- CLI konuşmayı metin olarak yönetir. Yörünge görselleri yalnızca bu görevde ana modele giden isteklere ekler. Görseli yardımcı ajanlara, Muşmula’ya, istem kontrolcüsüne veya arama dizinine eklemez. Modelin yanıtında yazıya dökülen bilgiler normal sohbet metni gibi saklanabilir ve hafızaya girebilir. HTTP kullanıyorsanız görsel de ağda şifrelenmeden iletilir.
- Arşivde yalnızca ek sayısı tutulur. Son dört görselli mesajın küçük resimlerine ve yeniden deneme için kopyalarına açık sohbette geçici olarak erişilebilir. Sohbet, proje klasörü, sağlayıcı veya mod değiştiğinde ekleri tekrar seçin. Yeni bir mesaj eski görseli kendiliğinden göndermez.

### Ana ajanın düşünme düzeyi

Düzey seçimi o sohbette saklanır. Varsayılan **Dengeli**. Her turda düşünme ile yanıt için toplam üst sınır uygulanır. Diğer ajanların ve onay denetiminin ayarları değişmez.

| Düzey | Kullanım | Qwen isteği | Tur başına üst sınır |
| --- | --- | --- | --- |
| Hızlı | Kısa yanıtlar | Düşünme kapalı | 8.192 token |
| Dengeli | Günlük işler | low | 8.192 token |
| Max | Planlama ve kod inceleme | high | 16.384 token |
| Ultra | Derinlemesine inceleme | xhigh | 24.576 token |

Model daha az düzey sunuyorsa menü kullanılacak desteklenen düzeyi gösterir. Sunucunun bağlam sınırı, yükü ve modelin ürettiği yanıt süreyi etkiler. Seçilen düzey sabit bir hız veya asgari düşünme süresi sağlamaz.

### Kalan bağlam

Halkaya tıklayın. Etkin kapasite, kullanılan ve kalan token sayıları açılır. Yanıtın ardından sunucu kullanım bildirmişse ana modelin son turundaki girdi ve çıktı ayrı gösterilir. Aynı görevdeki tüm çağrılar ve yardımcı ajanların tüketimi bu sayıya eklenmez. Sonraki görevde içerik yeniden hazırlanır.

**≈** işareti yazarken veya ölçüm yokken Mac’te yapılan yaklaşık metin hesabını belirtir. Görsel tokenları, sistem talimatları, araçlar ve getirilen anılar bu tahmine dahil edilmez. Sunucu kapasite bildirmiyorsa açılır pencerede bu sohbet için elle bir değer girebilirsiniz. Değeri silip **Sıfırla** ile önceki ölçüme dönebilirsiniz. Bu ayar modelin sunucudaki kapasitesini değiştirmez.

## Uzaylı Muşmula ve elle onay

Elle onay gerektiren dosya, terminal ve önizleme testi önerilerinde **Uzaylı Muşmula** işlemin etkisini ve onayın neden istendiğini açıklar. “Uygun görünüyor”, “Dikkat” ve “Emin değilim” birer yorumdur. Kararı siz verirsiniz. Dosya yolunu ve değişecek satırları **Değişiklikleri göster** ile, terminal komutunu ve test adımlarını doğrudan pencerede inceleyebilirsiniz.

- **Beklerken** hiçbir öneri zaman geçtiği için kabul veya reddedilmez. Uygulama ve görev açık kaldığı sürece karar verebilirsiniz. Görevi durdurmak veya uygulamadan çıkmak bekleyen izni iptal eder. Kararlar başka bir göreve taşınmaz.
- **Yorum** önce bu Mac’te hazırlanır. Unsloth ajanında bağlantı izniniz geçerliyse Muşmula ayrı bir sistem istemiyle aynı modeli çağırabilir. Muşmula güncel isteğinizi, varsa kontrolcünün düzenlediği metni, işlem türünü, göreli yolu, modelin önerisini ve neden onay istendiğini görür. Aynı sohbetteki son tamamlanmış soru ve yanıttan birer kısa alıntı, geçerli plan, etkin adım ve son sekiz işlemin durumları da filtrelenerek gönderilebilir. Başka sohbetler, ham araç çıktısı ve önerinin dışındaki dosya içeriği eklenmez. Hassas görünen girdilerde, bağlantı sorunu veya geçersiz yanıtta yerel açıklama kalır. Tarama tüm hassas bilgileri yakalamayabilir. HTTP üzerinden gönderilen iletiler şifrelenmez.
- **Sadece danışmanlık** yapan bu çağrının hiçbir aracı veya onay yetkisi yoktur. Ana ajanın ve otomatik kontrolcünün istemleri ayrıdır. Yorum beklerken karar verebilirsiniz. Yorum için 30 saniye ayrılır. Gecikmiş cevaplar yeni bir pencerede gösterilmez. Yerel uyarı, model olumlu cevap verse de korunur.
- **Güvenlik kontrolleri** karar verildikten sonra da sürer. Dosya önerisi ve test edilecek ana HTML içeriği beklerken değişmişse eski öneri uygulanmaz. Elle başlatılan önizlemede sayfanın kullandığı yerel resimler ve diğer kaynaklar açılış anında yüklenebilir. Kabuk komutu için 60 saniyelik, test için 35 saniyelik çalışma sınırı onaydan sonra başlar.
- **EVREN’de uzun bekleyişte** Yörünge, 25 saniyeyi aşan MCP çağrısını geçici bir kimlikle eşleştirir. EVREN’in ilgili CLI süreci kapanabilir. Yerel işlem ve tek kullanımlık karar kanalı açık kalır. Yörünge, işlem tamamlanınca gerçek araç sonucunu konuşmadaki yerine koyar ve doğrulanmış CLI ile devam eder. Öneriyi tekrar çalıştırmaz. Bekleme bilgisi bellektedir, uygulama yeniden başlatıldığında geri yüklenmez.

## Tek görev için izin

Üç CLI ajanından birinde dosya ve testler için otomatik onay kapalıyken, uygun bir dosya veya test önerisinde **Bu görevde yalnızca bu dosya için otomatik onaya izin ver** kutusunu işaretleyebilirsiniz. Kutu başlangıçta boştur. İlk işlemi kendiniz onaylarsınız.

- Dosya oluşturur veya düzenlerseniz kontrolcü aynı dosyadaki sonraki küçük düzenlemeleri ve HTML ise çevrimdışı testleri inceleyebilir. Testle başlayan izin yalnızca aynı sayfanın testlerini kapsar.
- Kontrolcü her öneriyi aynı modelle ayrıca değerlendirir. Asıl isteği, planı, işlem durumlarını ve ajanın ilettiği değişikliği veya test adımlarını görür. Görev izni mesajınızı yeniden yazmaz. Yerel kontrollerden veya modelden geçemeyen öneriler otomatik uygulanmaz.
- Küçük düzenleme için ortak baştaki ve sondaki baytlar çıkarılınca değişen bölüm iki sürümde de en fazla 4 KiB olabilir. Dosyanın son onaylı sürümü doğrulanır. Başka bir dosya, dışarıdan yapılan değişiklik ve terminal komutları bu yetkinin dışındadır.
- Mesaj kutusundaki kalkandan izni kaldırabilirsiniz. Görev bitince veya durdurulunca izin kapanır. Bir sonraki mesaja taşınmaz. Daha geniş oturum izni ayrıca açılır.

## Dosya ve test onayı

Üç CLI ajanından birinde bir proje klasörü seçin. Mesaj kutusundaki kalkanı açıp kapsamı okuyun ve **Dosya ve testleri otomatik onayla** düğmesine basın. Başlangıçta kapalıdır. Etkin durumdaki sayı, verilen otomatik onayları gösterir. İşlemin başarı durumunu yanındaki etkinlik satırından kontrol edin.

**Dosya ve testlerde sor** ile dosya ve testler için otomatik onayı kapatın. Başlamış bir işlemi kesmek için **Durdur** düğmesini kullanın. Daha önce uygulanmış işlemleri **Geri al** ile inceleyebilirsiniz. Sohbet, proje, klasör, model veya ajan modu değiştiğinde bu izin sıfırlanır. Uygulama yeniden açıldığında da kapalıdır. [Güvenli terminal](#güvenli-terminal) tercihi bu ayardan bağımsızdır.

### Kontrolcü ne yapıyor?

1. Gönderim izninizden sonra kayıtlı Unsloth modeline ayrı bir istek gider. Kontrolcüye araç, terminal veya doğrudan dosya erişimi verilmez. Bu sürümde ana ajan ile kontrolcü aynı modeli ayrı konuşma bağlamlarında kullanır. Ek denetimler model çağrısı ve bekleme süresi ekler.
2. Kontrolcü proje klasörünün adını, asıl mesajı ve aynı sohbetin son üç başarılı soru ve yanıt çiftinden kısa alıntıları görür. Açık isteği korur. Anlamı bağlamdan çıkıyorsa hatalı bir mesajı baştan yazabilir. Sohbette asıl metni, **Kontrolcü** satırında denetlenen metni görürsünüz. Ana modele ikisi birlikte gider. Tanınan bir dosya adı değişirse, istek belirsizse veya kontrolcü 35 saniyede geçerli yanıt vermezse taslak korunur ve ana görev başlamaz.
3. Her uygun öneride kontrolcü asıl istek, düzeltilmiş metin, mevcut plan, yakın işlem durumları ve önerilen dosya farkını veya test adımlarını karşılaştırır. Önce Mac’teki kurallar çalışır. Sonra kontrolcü değerlendirir. Şüpheli kararda veya 30 saniye içinde doğrulama gelmezse elle inceleme açılır. Elle verilen kararlar için süre sınırı yoktur.
4. Yörünge dosya önerisini yerel kopyadan yeniden hesaplar. Yazıcı, değişiklik uygulanırken dosya yolunu, klasör ve dosya kimliğini, izinleri ve içerik özetini tekrar kontrol eder. Değişmiş veya eşleşmeyen öneri iptal edilir. Modelin sohbet yanıtı izin sayılmaz.
5. Oturum izniyle otomatik test yalnızca bu izin sırasında otomatik yazılmış ve geri alma kaydı hâlâ geçerli bir HTML dosyasını açar. WebKit, doğrulanan dosyanın bellekteki kopyasını kullanır. Ağ ve diğer proje dosyalarından kaynak yüklemek kapalıdır. Test bitince ana ajana durum ve başarılı adım sayısı döner.

### Sınırlar

- Yalnızca **Belgeler** veya **Masaüstü** altındaki size ait, yerel ve ayrı bir proje klasörü uygundur. Bu iki klasörün kendisine, sistem konumlarına, gizli dizinlere, uygulama paketlerine ve bağlantılı yollara otomatik izin verilmez.
- Basit adlı, tek uzantılı, en fazla 32 KiB boyutunda UTF-8 HTML, HTM, CSS, MD ve TXT dosyaları değerlendirilebilir. Çalıştırılabilir dosyalar, dosya boşaltma, büyük ölçüde içeriği kaldıran düzenlemeler ve hassas veri ya da dış kaynak işareti taşıyan değişiklikler kapsam dışındadır. ☁️ gibi tek simgeye eklenmiş emoji gösterim işareti tek başına engel oluşturmaz. Diğer gizli karakterler denetlenir. Aynı dosyanın uzak iki satırındaki küçük düzeltmeler ve sabit erişilebilirlik etiketleri de değerlendirilebilir. Silme ve riskli içerikler elle incelemeye geçer. Temel dosya kurallarını ihlal eden işlemler engellenir.
- Terminal komutları, Python çalıştırma, geri alma ve model bağlantısı izinleri ayrıdır. **İzin ver ve hatırla** sadece bağlantı iznini hatırlar.
- Model yanılabilir ve içerik taraması bütün riskleri tespit edemez. Yalnızca güvendiğiniz, modelle paylaşılabilen projelerde etkinleştirin. Otomatik onay, tarayıcıda veya terminalde sonradan kendiniz çalıştırdığınız dosyalara bir güvence sağlamaz. HTTP bağlantısında model istekleri şifrelenmez.

## CLI ajanlarıyla planlama, test ve geri alma

Bir proje klasörü açıp **EVREN · Ajan**, **Claude Code** veya **Codex CLI** seçin. Örnek bir istekle başlayabilirsiniz.

> Küçük bir sayaç yap. Önce görev planını göster. Tek HTML dosyasında Artır düğmesine her basışta puan bir artsın. Sağ panelde Artır’a basıp 1 göründüğünü doğrula ve planı güncelle.

### Canlı görev planı

Seçilen CLI, Qwen’in `todo_write` ile bildirdiği görev listesini aktarır. Plan sohbet kutusunun üstünde görünür. Mor işaret o anda yapılan işi, yeşil işaret tamamlanan adımı gösterir. Başlığa tıklayarak listeyi daraltabilirsiniz. Yanıt bittiğinde son plan mesajda kalır. Plan en çok sekiz adımdır. Model plan bildirmezse plan kartı görünmez. İşaretler modelin bildirimidir. Testin gerçek sonucunu **Önizleme testi** satırında görebilirsiniz.

### Oyna ve denetle

Bir HTML projesi seçin ve görsel destekli Unsloth modelini bir CLI ajanıyla açın. Mesaj kutusundaki **Oyna ve denetle** seçeneğine, ardından **Bu görev için aç** düğmesine basın. İstediğiniz sonucu yazın. Örneğin aşağıdaki isteği gönderebilirsiniz.

> Oyunu başlatıp sağ ok tuşuyla Ay’a git. Puan artmazsa ilgili kodu düzeltip aynı hamleyi yeniden dene. Hangi hamleyi doğruladığını söyle.

Açık bir HTML sayfasında **Önizle → Qwen ile test** menüsünü de kullanabilirsiniz. **Oyna, düzelt ve tekrar dene** hata halinde hedefli bir düzeltme ister. **Yalnızca oyna ve denetle** dosyayı koruyan bir test isteği hazırlar. **Alan işaretle** ile bir dikdörtgen çizin. Taslağa bölgenin 0–1000 ölçeğindeki konumu eklenir. Bölge, tam sayfa testi için yol gösterir. Görüntü gönderiminde kırpma uygulanmaz. Menünün hazırladığı taslağı gönderene kadar test başlamaz.

Seçilen CLI görev akışını ve MCP araç çağrılarını yönetir. Qwen `test_preview` ile deneme adımlarını önerir. Yörünge bu adımları yalnızca sağdaki çevrimdışı WebKit sayfasında uygular. Uygulama macOS ekranını kaydetmez, sistem fare ve klavyesine müdahale etmez. `click` görünen düğmeye basar, `expect` metin arar, `wait` bekler. Görsel denemede `visual=true` ile üç ek seçenek açılır.

- `tap` ile sayfada veya oyun tuvalinde bir noktaya basılır. Sol üst (0, 0), sağ alt (1000, 1000) kabul edilir.
- `key` yön tuşları, W/A/S/D, boşluk veya Enter tuşuna kısa bir basış gönderir. Bazı oyunlar yazılımın ürettiği olayları kabul etmeyebilir.
- `observe` görsel inceleme için kullanılır. Tek başına etkileşimi doğrulamaz.

Her test sayfayı baştan açar ve en fazla 10 adım, 18 saniye toplam bekleme ve 35 saniye uygulama süresi içerir. Onay bekleme süresizdir. Model değerlendirmesi ayrıca yapılır. **Oyna ve denetle** açıkken doğrulamadan bitirmeye çalışan ana modele en fazla bir hatırlatma yapılabilir. Her kullanıcı isteğinde en fazla üç görsel deneme vardır. Onaylar, modelin aracı çağırması ve görev sınırları sonucu etkiler. Durdurma veya ret halinde yeni bir izin üretilmez.

#### Muşmula’nın kararı

İlk onaylı hamleden önce ve son adımdan sonra ya da bir adım başarısız olduğunda iki kare alınır. Muşmula aynı Unsloth modeline ayrı, araçsız bir istek gönderir. Bu istek görevinizi, adımları, tamamlanan adım sayısını, testin durumunu ve kareleri içerir. Karar Qwen’e test verisi olarak iletilir. Karar dosya veya komut izni vermez.

- **Etkileşim doğrulandı** için hamle yapılması, adımların geçmesi, görüntülerde fark olması ve Muşmula’nın sonucu doğrulaması gerekir. Denenmemiş seviyeler, cihazlar ve senaryolar için garanti vermez.
- **Düzeltme gerekiyor** bir sorun bulunduğunu, **Kanıt yetersiz** sonucun doğrulanamadığını gösterir. Qwen izinler dahilinde küçük bir düzeltme önerebilir. Değişiklikten sonra tekrar deneme gerekir. İkinci model çağrısı aynı modelin hatasını tekrarlayabilir.
- Karelere tıklayıp büyütebilirsiniz. Son görsel sonucun kareleri ve Muşmula’nın kısa yorumu geçici bellekte tutulur. Arşivde sonuç durumu, deneme sayısı ve normal sohbet metni kalır. Ana modelin metne döktüğü ayrıntılar sohbet geçmişine ve açıksa hafızaya girebilir.

#### İzin ve paylaşım

Görsel testte iki JPEG (her biri en fazla 1000 piksel uzun kenar ve 400 KiB) yalnızca seçili Unsloth modeline, Muşmula denetimi ve Qwen’in değerlendirmesi için gider. Ham kareler CLI geçmişine, MCP yanıtına veya yardımcı ajanlara eklenmez. Sağ paneldeki görünür metin ve resimler karelere girebilir. HTTP bağlantısı şifresizdir.

Önceden normal testlere verdiğiniz otomatik izin tek başına görüntü paylaşımını açmaz. **Oyna ve denetle** etkinse mevcut otomatik onay kurallarını geçen testlerde de kareler gönderilir. Diğer görsel testler için arayüzde **Oyna ve görüntüleri gönder** izni istenir. Otomatik testler yalnızca onaylı HTML içeriği ile çalışır. Sayfa başka proje dosyalarına bağlıysa elle denetimi tercih edin. Dosya değişiklikleri ve terminal için mevcut izinler korunur.

#### Metin ve düğme testi

**Önizle → Qwen ile test → Metin ve düğme testi** klasik senaryoyu hazırlar. Bu senaryoda en az bir görünür metin kontrolü gerekir. EVREN’e yalnızca durum ve tamamlanan adım sayısı döner. Kare gönderilmez. Paneldeki durdurma düğmesiyle denemeyi bitirebilirsiniz.

Test aracı projedeki HTML ve HTM dosyalarını destekler. Sohbet kod blokları, Python, uzak siteler ve masaüstü uygulamaları kapsam dışındadır. Test senaryosu kendi JavaScript kodunu gönderemez.

### Dosya değişikliklerini geri alma

Görev bittikten sonra **Dosya oluşturma** veya **Dosya düzenleme** satırının altından **Geri al** seçin. Gösterilen ters farkı kontrol edin. Düzenleme önceki içeriği geri yükler. Yeni dosyada **Dosyayı sil ve geri al** yalnızca o dosyayı siler, klasörleri korur.

Son 40 dosya işleminin kaydı bu uygulama oturumunda bellekte tutulur. Aynı dosyanın değişikliklerini son değişiklikten başlayarak geri alın. Dosya veya yolu sonradan değiştiyse Yörünge işlemi durdurur. Terminal komutları ve elle yapılan düzenlemeler bu kapsama girmez. Uygulama kapatıldığında plan, test ayrıntıları ve geri alma kayıtları silinir.

## Sohbetin sağında program çalıştırma

Güvendiğiniz bir proje klasöründe **Önizle** düğmesine basın veya **⇧⌘P** kullanın. Panel önce `index.html` dosyasını arar. Başka bir dosyaya geçmek için panelin üstündeki dosya adına tıklayın. Tamamlanan yanıtlardaki HTML ve Python kod bloklarını da **Önizle** ile açabilirsiniz. Yeni dosya oluşturma veya düzenleme işlemi bittiğinde desteklenen dosyalar için **Sağda önizle** görünür.

- **Web** — Yerel HTML, CSS, JavaScript ve PNG, JPEG, GIF, WebP dosyaları desteklenir. Sayfa açıldığı anda betikleri de çalışır. Uzak kaynaklar, sunucu istekleri ve sayfadan başka adrese geçiş kapalıdır. Sohbetten açılan HTML proje dosyalarını yükleyemez. Derleme veya geliştirme sunucusu gerektiren projelerde önce bağımsız bir HTML çıktısı hazırlayın.
- **Python** — Tek dosyanın kodunu inceleyip **Çalıştır → Bir kez çalıştır** seçin. Yerel çalıştırıcı her seferinde yeni bir geçici klasörde `python3 -I -B main.py` çalıştırır. Proje dosyaları kopyalanmaz. Ağ ve etkileşimli giriş kapalıdır. Süre sınırı 60 saniyedir. Çıktı aynı panelde görünür ve modele iletilmez. Bu görünüm masaüstü uygulama pencerelerini desteklemez.
- **Görünüm** — Ayırıcıyı sürükleyerek genişliği değiştirin. Çift tıklayınca varsayılan genişliğe döner. Web önizlemesinde telefon simgesi dar ekranı gösterir. **Kod** sekmesine geçip geri dönmek açık sayfanın durumunu korur.
- **Yenileme** — Dosya değiştiğinde **Yenile** veya **⌥⌘R** ile tekrar yükleyin. Yenileme web sayfasının durumunu sıfırlar. Python dosyaları her çalıştırmada onay ister. Sohbet veya proje değişince panel kapanır.

Metin dosyaları UTF-8 biçiminde ve en fazla 256 KiB olmalıdır. Yerel görsel başına sınır 4 MiB’dir. Panelin dosya seçimi ve önizlemesi bu Mac’te çalışır. EVREN CLI üzerinden verilen ajan görevlerinin dosya ve terminal onayları ayrıdır.

## Unsloth ve EVREN ile ilk ajan görevi

**Ayarlar → Bağlantılar → EVREN · Unsloth** üzerinden yerel Qwen modelini seçin. Yeni sohbette mesaj kutusundaki **EVREN · Ajan** düğmesini kontrol edin. İki bağımsız görevi aynı anda başlatmak için **İki yardımcı çağır** taslağını kullanın veya kendi isteğinizi yazın.

> İki yardımcıyı paralel çalıştır. Biri projenin başlangıç noktasını, diğeri testlerin nasıl çalıştırıldığını bulsun. Raporları birleştir. Sonra KURULUM.md için bir değişiklik öner ve kararımı bekle.

- **EVREN · Ajan** varsayılan Unsloth ajanıdır. Kurulu EVREN CLI ana konuşmayı yürütür. Model, Unsloth’ta seçtiğiniz Qwen’dir. EVREN kendi `task` aracıyla aynı model üzerinde `explore` yardımcıları başlatır. İki yardımcı aynı turda, toplam dört yardımcı tek istekte çalışabilir. Yardımcıların yetkisi okuma ve raporlamayla sınırlıdır.
- **EVREN · Plan** dosya değişikliği ve komut çalıştırma yetkisi vermez. Önceki sürümden gelen mesaj içeren sohbetler bu modda açılır. Açıkça seçtiğiniz plan modu sonraki yeni sohbette korunur.
- **Yörünge · Ajan** modu karşılaştırma amacıyla elle seçilebilir. Yerel Swift ajanı Unsloth’a doğrudan bağlanır ve yardımcılarını yönetir. CLI sorunu olursa bu moda otomatik geçiş yapılmaz. Karşılaştırmadan sonra yeni sohbet açtığınızda EVREN ajanına dönülür.
- Sunucuya veri gönderme izni her mod için ayrıdır. **İzin ver ve hatırla** dosya yazma veya komut çalıştırma yetkisi vermez. Elle incelemede hedef klasörü ve farkı ya da tam komutu kontrol edin. **Reddet** aynı istek boyunca diğer yazma ve komut önerilerini de engeller. Önceden onaylanmış işlemler geri alınmaz.

### Bir istek uzun sürerse

Yanıtın altında geçen toplam süre, tur numarası ve o anki işlem görünür. Qwen’in düşünme içeriği ve tamamlanmamış araç girdileri gösterilmez. Sekiz saniye yeni veri gelmezse bekleme süresi görünür. Tek model çağrısında 60 saniye veri gelmezse veya tek tur beş dakikayı aşarsa istek durur. EVREN model ya da araç çalıştırmadan 90 saniye sessiz kalırsa da görev durdurulur. Kullanıcı onayı ve komut yürütme ayrı sürelerle izlenir.

Yörünge, dosya önerisinin tüm parçalarını aldıktan sonra doğrular ve EVREN’e iletir. Bu sırada EVREN uzun süre veri görmeyebilir. 0.16.2 ile proje görevlerinin geçici EVREN profilinde akış bekleme süresi 315 saniye, istek süresi 330 saniye olarak ayarlanır. Böylece model gerçekten durursa önce Yörünge’nin yukarıdaki denetimleri devreye girer. Kurulu CLI’nin kişisel ayarları değişmez. Çıktı sınırında kesilen bir araç çağrısı kısmen uygulanmaz.

Bir görev yarım kalırsa önce klasördeki dosyaları kontrol edin. Başarısız turun istemi ve yardımcı raporları sonraki mesaja otomatik eklenmez. Kalan isteği kısaca yeniden yazın. Yeni bir uygulama için ayrı, boş bir proje klasörü kullanın.

**İsteği taslağa al** son yarım kalan isteği boş mesaj alanına getirir. Göndermeden önce düzenleyebilir, daha önce kabul ettiğiniz işlemleri kontrol edebilirsiniz. Otomatik tekrar yapılmaz. Görev sürerken yazdığınız mesaj da kendiliğinden gönderilmez.

### EVREN ajanının çalışma biçimi

1. Yörünge, EVREN çalıştırılabilir dosyasını ve seçili Unsloth profilini kontrol eder. Model ve yerel MCP bağlantısı için birbirinden bağımsız, tek oturumluk anahtarlar kullanır. Unsloth anahtarını macOS yardımcısı yönetir. EVREN’e kişisel anahtar verilmez. Her istekte yeni bir EVREN profili açılır. Geçmiş ve isteğe bağlı BGE-M3 hafızasını Yörünge sağlar.
2. CLI, macOS koruma profili altında çalışır. Ağ erişimi geçici yerel aracı servise sınırlandırılır. Seçilen klasörün filtrelenmiş metin kopyası salt okunur sunulur. EVREN kendi `list_dir`, `read_file`, `grep` ve `glob` araçlarını kullanabilir. Klasör seçmeden sohbet ve yardımcılar kullanılabilir.
3. Kopyada dosya başına 256 KiB, toplam taramada 24 MiB, 1.500 dosya, 15.000 dizin girdisi, sekiz dizin derinliği ve dört saniye sınırları vardır. Gizli yollar, bazı yaygın anahtar kalıpları ve bağlantılar elenir. Filtre bütün sırları tanıyamaz. Yalnızca modelle paylaşılabilecek klasörleri seçin. **EVREN CLI** satırının ayrıntılarında kopyalanan dosya sayısı ve tarama sınırı bilgisi görünür.
4. EVREN’in yerleşik yazma ve kabuk araçları devre dışıdır. Ana ajan `mcp__yorunge__create_file`, `mcp__yorunge__edit_file` ve `mcp__yorunge__run_command` ile öneri iletebilir. CLI’nin `--allow` seçeneği yalnızca bu önerilerin yerel onay mekanizmasına ulaşmasını sağlar. Asıl klasördeki eylem için Swift yardımcısı tek kullanımlık kimlikle GUI’den karar bekler. Otomatik dosya kararları ayrıca önerinin içerik özetine bağlanır. Güvenli terminal, otomatik okumadan önce komutu ve hedefi yeniden doğrular. Onay bekleyişi HTTP isteğinin süresinden bağımsızdır. Kabuk komutunun süresi en çok 60 saniyedir.
5. Onaylı eylemlerden sonra okuma kopyası tazelenir. Başka uygulamalarda eşzamanlı değişiklik yaptıysanız sonraki istekte yeni kopya alınır. Raporlar, retler, komut çıktısı ve dosya önizlemeleri sohbetin işlem satırlarından incelenebilir. İşlem satırlarının ayrıntıları arşive kaydedilmez. Yanıt metnine giren bilgiler sohbet geçmişinde kalabilir.

## Projeler ve sohbet geçmişi

Sol menüde **Projeler → +** veya **⇧⌘N** ile proje oluşturun. Yalnızca ad verebilir ya da bir çalışma klasörü seçebilirsiniz. Klasör seçerseniz bu projedeki yeni sohbetler o klasörle açılır. Proje adının yanındaki kalem yeni bir proje sohbeti başlatır. Üstteki **Yeni sohbet** ve **⌘N** ise projesiz sohbet açar.

- Eski sohbetler ilk açılışta çalışma klasörüne göre gruplanır. Klasörsüz sohbetler **Sohbetler** altında kalır. Projeleri açıp kapatabilir, sabitleyebilir ve yeniden adlandırabilirsiniz. Proje altındaki kısa listede sabitlenenler önde gelir. **Tümünü gör** proje geçmişini açar.
- Konuşmanın **… → Projeye taşı** menüsünden mevcut veya yeni bir proje seçin. **Projeden çıkar** sohbeti projesiz yapar. Taşıma işlemi sohbetin dosya erişimini, çalışma klasörünü, modelini veya sunucusunu değiştirmez. Bir projeyi kaldırmak konuşmaları ya da dosyaları silmez.
- **⌘F** açık projeyi, proje dışındayken tüm sohbetleri arar. Bir projenin yanındaki büyüteç ile o projede doğrudan arama yapabilirsiniz. **Sohbetler** başlığındaki saat simgesi tüm geçmişi açar. Üstteki menüden başka proje, **Projesiz** veya **Tüm sohbetler** seçin. **Tümü**, **Sabitlenenler**, **Taslaklar** ve **Arşiv** sekmeleri sonuçları süzer.
- Başlık, taslak, mesaj, proje ve klasör adları Mac’te taranır. Örneğin “igdir” yazmak “Iğdır” geçen konuşmayı bulur. Her sohbet için bir sonuç gösterilir. **↑ ↓** ile gezinip **Return** ile açın. Mesaj eşleşmesinde ilgili mesaja gidilir. Metin araması çevrimdışı çalışır.
- **Arşivle** sohbeti kenar çubuğundan gizler. Konuşma **Tümü** ve **Arşiv** içinde aranabilir. **Arşivden çıkar** ile geri getirebilirsiniz. Arşivdekiler otomatik Qwen hafızasına kaynak olmaz. Manuel anlam aramasında bulunabilir.
- **⇧⌘F** ile BGE-M3 anlam aramasını açabilirsiniz. Proje filtresi içerik modele gitmeden uygulanır. Kişisel notları ekleme seçeneği sadece **Tüm sohbetler** kapsamında kullanılabilir. Metin aramasından anlam aramasına geçince proje ve sorgu korunur, sekme filtreleri uygulanmaz.

## Grafikler ve şemalar

Sol menüde **Grafikler ve şemalar** bölümünü açın. Çizgi, sütun, halka, akış şeması, zaman çizelgesi ve tablo örneklerini model bağlantısı olmadan inceleyebilirsiniz. **Sohbette dene** seçtiğiniz isteği taslağa ekler. Taslak doluysa örnek isteği kopyalayabilirsiniz. Gönder düğmesine basana kadar istek modele gitmez.

Doğrudan “Ocakta 12, şubatta 21, martta 17 görev tamamladık. Çizgi grafiğiyle göster.” yazabilir veya mesaj kutusundaki **Grafik** düğmesinden bir tür seçebilirsiniz. **Türü model seçsin** ile görselleştirme kararı modele bırakılır. Seçim tek bir yanıt için geçerlidir. Normal kullanımda **İsteğe göre** seçeneği açık kalır.

- Grafiğin bir noktasını seçerek değerleri, akış şemasında bir adımı seçerek bağlantıları inceleyin. **Veri** ile tabloyu açabilirsiniz. Uygun verilerde grafiğin türünü yanıtı yeniden üretmeden değiştirebilirsiniz. Paylaşım menüsü, sekmeyle ayrılmış verileri veya görseli kopyalar ve PNG dosyası kaydeder.
- Eski sohbetlerde desteklenen sayısal Markdown tablolarında **Grafiğe çevir** seçeneği görünür. Basit Mermaid akış şemaları da doğrudan çizilir. Gelişmiş Mermaid komutları desteklenmez.
- Çizgi ve sütun grafiklerinde en fazla 36 etiket ve 4 seri, halka grafiklerinde tek seride 2–8 pozitif değer desteklenir. Akış şeması en fazla 12 adım ve 18 ok, zaman çizelgesi en fazla 12 olay, tablo en fazla 6 sütun ve 36 veri satırı içerebilir.
- Model metin ve yapılandırılmış veri üretir. Yörünge biçimi denetler ve görseli Mac’te çizer. Çizim için modelden gelen kod çalıştırılmaz, ek bir web servisine veri gönderilmez. Mevcut sohbet, dosya ve bağlantı izinleri geçerlidir. Bu özellik internetten otomatik veri toplamaz. Özellikle önemli kararlar için değerleri ve ilişkileri özgün kaynaktan doğrulayın.

## Ayarlar

Sol alttaki dişliye tıklayın veya **⌘,** kullanın. **Bağlantılar** sekmesi açılır. Üstteki model adı da bu sekmeye gider. **Profil ve hafıza**, **Kısayollar** ve **Güncellemeler** aynı pencerededir. Projesiz sohbetlerde sabitlenenlerin ardından tarihe göre gruplanmış konuşmalar yer alır.

- Bağlantı kartını seçerek ayrıntıları inceleyin. Onay işareti mevcut sohbetin bağlantısını gösterir. **Bağlantıyı kullan** yeni sohbet açar ve önceki sohbeti taslağıyla birlikte geçmişte tutar. **Vazgeç** bağlantıyı değiştirmez. Unsloth kurulum penceresindeki kayıt ve gönderim izni düğmeleri bağımsız çalışır.
- **EVREN · Unsloth** için **Test et**, kayıtlı sunucudaki model listesini Anahtar Zinciri’ndeki anahtarla kontrol eder. HTTP kullanıyorsanız test sırasında da anahtar şifresiz iletilir. **LM Studio** ve **EVREN CLI · Yerel** için aynı düğme yazdığınız adresteki sohbet modellerini listeler. Bulut hesabı ve modelleri için **İnternetten model listesini al** düğmesini kullanın.
- **BGE-M3 · Yerel hafıza** testi bu Mac’teki modele yalnızca sabit bir örnek metin gönderir ve 1.024 boyutlu geçerli bir sonuç bekler. Testler sohbetleri veya dosyaları kullanmaz. Gösterilen süre testin toplam süresidir, yanıt üretim hızını ölçmez.

## EVREN CLI güncellemeleri

Sol alttaki dişliden veya **⌘,** ile **Ayarlar → Güncellemeler** bölümünü açın. **Şimdi denetle** kurulu sürümü [EVREN CLI topluluk projesinin GitHub sürümüyle](https://github.com/evrencli/evrencli/releases/latest) karşılaştırır. GitHub'ın “latest” olarak sunduğu sürümün adında alfa ibaresi olabilir. Yörünge, denetim için GitHub'a tek bir sürüm bilgisi isteği yapar. Bu isteğe sohbetler, proje bilgileri, model adresi veya anahtarlar eklenmez.

- Sürüm denetimi yalnızca elle başlatılır. Sonuç ve tarih bu Mac’te saklanır. Eski sürümde otomatik denetim açık olsa bile zamanlanmış istek veya otomatik yeniden deneme yapılmaz.
- Uygun bir sürüm bulunduğunda dişlinin yanında indirme işareti görünür. **Güncelle** ile Yörünge ve Terminal’in ortak kullandığı `~/.local/bin/evren` dosyası güncellenir. Otomatik kurulum yapılmaz. Güncelleme başlarken paket ve sürüm yeniden kontrol edilir.
- Yalnızca Apple Silicon için taşınabilir paket alınır. GitHub API’nin sunduğu SHA-256 değerleri ile indirilen paket ve `SHA256SUMS.txt` karşılaştırılır. İki kayıt da aynı yayın kaynağından gelir. Bağımsız yayıncı imzası garantisi yoktur. Arşivdeki kurulum betiği çalıştırılmaz. Yalnızca `evren` programı çıkarılır ve macOS kod bütünlüğü kontrolünden geçer.
- Kurulum öncesi ve sonrasında CLI, geçici profil ve boş projeyle macOS korumalı işleminde denenir. Rastgele bir yerel test portu üzerinden model listesini, model seçimini, plan modunu, oturum kaydetmeme seçeneğini, akışlı JSON yanıtını, `todo_write` ile görev planı bildirimini, bir `explore` yardımcısını ve geçici bir MCP yankı aracını sınar. İlk deneme başarısızsa çalışan dosya değiştirilmez. Değişimden sonraki deneme başarısızsa önceki dosya geri konur. Başarılı geçişte **Geri dön** düğmesi önceki doğrulanmış sürüme dönmenizi sağlar.
- Uyumlu çalıştırılabilir dosya SHA-256 değeriyle tanınır. Uyum kayıtları ve geri dönüş kopyaları `~/Library/Application Support/Yörünge/CLI` içinde tutulur. Doğrulanmış sürüm etkinleşince Yörünge CLI bilgilerini ve kataloğunu yeniler. Seçtiğiniz sunucu, Unsloth anahtarı, gönderim izinleri ve sohbetler korunur. **Uyumu test et** kurulu sürümü yerel olarak yeniden sınar.
- Yörünge dışında kurulan tanınmayan bir sürümde **Doğrula ve bağla** son paketi indirip dosyaları karşılaştırır ve eşleşirse uyum testinden geçirir. Kaynak değişirse veya yeni CLI çalışma biçimini değiştirirse uyumsuz sürüm kullanılmaz. Böyle bir değişiklik Yörünge için ayrı bir güncelleme gerektirebilir.

## Unsloth için gönderim izni

**İzin ver ve hatırla** seçeneği sonraki sohbetlerde ve uygulamayı yeniden açtığınızda aynı koşullarda geçerlidir. **Bu sohbet için izin ver** yalnızca o konuşma açıkken geçerlidir. **Ayarlar → Bağlantılar** (⌘,) bölümünden, herhangi bir mesaj göndermeden **İzni hatırla** ile izin verebilir veya **İzni unut** ile kaldırabilirsiniz. Diğer izinler varsa **… → Tüm izinleri unut** tüm kayıtlı Unsloth gönderim izinlerini kaldırır.

Kalıcı izin çalışma modu, sunucu adresi (HTTP/HTTPS, IP ve port), model, seçilen proje yolu veya klasörsüz kullanım, otomatik Qwen hafızası, proje içinde Güvenli terminal tercihi ve profil paylaşım ayarlarıyla sınırlıdır. Eşleşmeyen bir bağlantıda yeni izin istenir. İzin için macOS uygulama tercihlerine yalnızca bu bilgilerin özeti kaydedilir. API anahtarı ayrı olarak Anahtar Zinciri’nde kalır. Aynı IP adresinin başka bir cihaza geçmesi halinde kayıtlı izni unutun. İzni hatırlamak HTTP bağlantısını şifrelemez. LM Studio, EVREN bulutu, dosya yazma ve komut çalıştırma onayları değişmez.

## Qwen hafızası ve otomatik RAG

**Profil ve hafıza → Qwen hafızası** ayarını açıp kaydedin. Sohbetleri hatırlama da açık olmalıdır. Etkin olduğunda mesaj alanında mor **Hafıza** düğmesi görünür. Her isteğe profil adınız eklenir. **Profilimi yerel modelle paylaş** ayarı ayrıca kişisel notları ekler. Kısa bir isim sormak için yeni bir sohbet açıp “Adım ne?” yazabilirsiniz.

- Aynı proje, çalışma klasörü, bağlantı türü, sunucu ve Qwen modelini kullanan tamamlanmış mesaj çiftleri arasından seçim yapılır. Projesiz sohbetler kendi aralarında, klasörsüz sohbetler de aynı projenin klasörsüz sohbetleriyle eşleşir. Yörünge dışındaki konuşmalar taranmaz. EVREN bulutuna otomatik hafıza gönderilmez.
- Bir mesaj gönderdiğinizde geçmişin uygun bölümleri ve sorgu bu Mac’teki BGE-M3 ile karşılaştırılır. Etkin sohbetin zaten gönderilen son sekiz turu aramada tekrarlanmaz. En fazla üç ilgili soru ve yanıt çifti, kaynak başlıkları olmadan kısaltılarak gönderilir. “Nerede kalmıştık?” yazarsanız önceki uygun sohbetin son tamamlanan mesaj çifti kullanılır.
- **Hafıza** satırını açarak hangi eski metinlerin isteğe eklendiğini açık oturumda görebilirsiniz. Bu satırın ayrıntıları sohbet arşivine kaydedilmez. Qwen yanıtında geçmişten aldığı bilgileri tekrarlarsa bunlar yanıt metnine dahil olur.
- Otomatik arama en yeni 1.000 mesaj çifti ve yaklaşık 3 MB metinle sınırlıdır. En fazla 2.000 parça değerlendirilir. Her aramada önbellekte olmayan en çok 24 yeni parça işlenir. Büyük arşivler kademeli taranır. **⇧⌘F** ile daha kapsamlı manuel arama yapabilirsiniz. Yakın eşleşme bulunamazsa, BGE-M3 çevrimdışıysa veya 12 saniye içinde yanıt gelmezse yeni bir alıntı eklenmeden devam edilir.
- Geçmişten eklenen metinler birer alıntıdır. Dosya ve terminal izinleri geri yüklenmez. Yaygın parola, anahtar ve zararlı talimat kalıpları otomatik aramadan çıkarılır. Bu filtre her hassas bilgiyi tanıyamaz. Etkin sohbetteki normal mesajları değiştirmez. Hassas bilgileri sohbetlere yazmayın.
- Yerel ağda gönderim izni arama öncesinde kontrol edilir. Seçtiğiniz Qwen sunucusu adınızı ve eklenen alıntıları da alır. HTTP trafiği şifrelenmez. Qwen hafızasını kapatmak geçmişi silmez. Sohbeti sildiğinizde arama dizini temizlenir. Daha önce başka yanıtlara giren kopyalar ayrı sohbetlerin içinde kalabilir.

## Anlam araması v0.1

**⇧⌘F** ile veya kenar çubuğundaki **Anlam araması** düğmesinden açın. **Örneklerle dene** yalnızca altı hazır Türkçe cümleyi ve bir örnek soruyu kullanır. Mevcut sohbetlerde arama yapmak için bir soru yazıp **Ara** düğmesine basın. Kelime araması **⌘F** ile çevrimdışı kullanılabilir.

- Arama, bu Mac'teki LM Studio'nun `http://127.0.0.1:1234/v1/embeddings` adresinde `text-embedding-bge-m3` modelini kullanır. 1.024 boyutlu vektör bekler. Sohbet bağlantısının adresini veya anahtarını kullanmaz. Yönlendirme kabul etmez. Model kapalıysa LM Studio'da modeli yükleyip sunucuyu bu Mac'te 1234 portunda çalıştırın.
- İstek üzerine görünür mesajlar ve sorgu yerel LM Studio'ya gider. Uygulama açılırken arama yapılmaz. İlk aramada en yeni konuşmalardan en çok 5.000 farklı parça alınır. Metinler boşlukları sadeleştirilerek, en çok 600 karakter ve yaklaşık 70 karakter örtüşmeyle bölünür. Taslaklar, ayrı araç çıktıları, onaylar, yarım kalan yanıtlar ve proje dosyaları taranmaz. Mesajlarda alıntılanan içerikler mesajın parçasıdır.
- Sıralama kosinüs benzerliğine ve Türkçe kelime eşleşmelerine dayanır. En fazla 12 sonuç gösterilir. Benzerlik, doğruluk garantisi vermez. **Mesaja git** kaynağı açar. **Taslağa ekle** seçili parçayı düzenlenebilir alıntı olarak ekler. Taslağı gönderdiğinizde içerik seçili sohbet modeline gider.
- **Kişisel notları da ara** sadece bu arama penceresinde geçerlidir. Notlar, örnekler ve sorgular arama dizinine eklenmez. Bu seçenek profilin sohbet modeliyle paylaşılmasını değiştirmez.
- Sohbet hafızası açıksa arama önbelleği içerik özetlerini ve vektörleri `~/Library/Application Support/Yörünge/Profil/bge-m3-v0.1.bin` içinde tutar. Vektörler hassas bilgi taşıyabilir. Ek uygulama şifrelemesi yoktur. LM Studio'nun kendi günlük ayarları ayrıca geçerlidir. Değişmeyen metinlerin vektörleri tekrar kullanılır. **Dizini temizle**, bir sohbeti silme ve sohbet hafızasını kapatma dizini temizler. Sohbet geçmişi kapalıyken dizin diske yazılmaz.

## Kişisel çalışma alanı

Sol alttaki **Ayarlar → Profil ve hafıza** bölümünden hitap adınızı ve kişisel notlarınızı düzenleyin. Adınız karşılama ekranında görünür. **Profilimi yerel modelle paylaş** başlangıçta kapalıdır. Açarsanız adınız ve notlarınız LM Studio ve Unsloth isteklerine eklenir. Yerel ağdaki sunucu bu bilgileri alır. EVREN bulutuna profil eklenmez. Önceki yanıtların içinde kalan kişisel bilgiler, aynı sohbetin bağlamında yer alabilir.

- **Sohbetleri hatırla** açıkken son konuşma, taslak, proje yolu, model, yanıt süreleri ve sabitlenen sohbetler geri gelir. İlk açılışta kayıtlı Unsloth profili varsa otomatik seçilir. Yalnızca açıkça hatırlanan Unsloth gönderim izinleri korunur. Bekleyen komutlar ve dosya onayları yeniden kullanılmaz. **Profil kayıtlı** göstergesi sunucunun erişilebilirliğini garanti etmez.
- **⌘F** ile başlık, mesaj, taslak veya klasör adına göre arayın. Konuşma satırında **…** ile sabitleyin, yeniden adlandırın veya silin. **⌘N** yeni sohbet açar, **⌘O** proje klasörü seçer, **⌘R** bağlantıları yeniler, **⌘,** bağlantı ayarlarını açar.
- **Return** mesajı gönderir. **Shift + Return** yeni satır açar. Öneri kartları, göndermeden önce düzenleyebileceğiniz taslaklar hazırlar. Kod bloklarını ayrı kopyalayabilirsiniz. Adım ayrıntıları yalnızca açık oturumda görünür.
- Hız göstergesi, modelin bildirdiği çıktı tokenı sayısını bekleme ve araç çağrıları dahil toplam süreye böler. İlk yanıt süresi ilk metin parçasına kadar geçen süredir.

**Profil ve hafıza → Verileri yönet** menüsünden profilinizi veya sohbetlerinizi ayrı ayrı sıfırlayabilirsiniz. Sohbetleri hatırlamayı kapatırsanız proje kayıtları, sohbetler ve taslaklar diskten silinir. Çalışma klasörleri korunur. Açık oturumdaki konuşmalar çıkışa kadar kalır. Profili sıfırlamak, daha önce sohbetlere yazdığınız bilgileri silmez.

## Unsloth Studio ile EVREN CLI

1. Unsloth Studio’da bir sohbet modeli yükleyin. Sunucunun OpenAI uyumlu API adresini alın. Aynı Mac üzerinde örnek adres `http://127.0.0.1:8888/v1`. Başka bir bilgisayar için onun erişilebilir özel IPv4 adresini, portunu ve `/v1` yolunu kullanın. `127.0.0.1` her zaman komutu çalıştıran bilgisayarı gösterir. Diğer cihaz yalnızca kendi döngü adresinde dinliyorsa doğrudan ağ bağlantısı kurulamaz.
2. Yörünge’de **Ayarlar → Bağlantılar → EVREN · Unsloth** üzerinden **Unsloth’u bağla** düğmesini seçin veya Terminal’de `evren-yerel unsloth kur` çalıştırın. İsterseniz adresi önceden doldurmak için kurulum komutunun sonuna yalnızca sunucu URL’sini ekleyin. API anahtarını açılan macOS penceresindeki gizli alana girin. Yerel ağda HTTP kullanıyorsanız uyarıyı okuyun ve yalnızca güvendiğiniz bağlantıda onay kutusunu işaretleyin. **Modelleri getir** ile modeli seçin, **Kaydet** ve **Tamam** düğmelerine basın. Bağlantı sırasında pencere açık kalır. Hata varsa aynı formda bilgileri düzeltip tekrar deneyebilirsiniz. Mümkünse yalnızca model çıkarımı için yetkilendirilmiş bir anahtar kullanın.
3. Terminalde `evren-yerel unsloth kontrol` ile kayıtlı modelin hâlâ sunucuda bulunduğunu doğrulayın. `evren-yerel unsloth` komutu EVREN’in etkileşimli oturumunu açar. Yörünge’de mesaj kutusundan EVREN ajanını veya plan modunu seçebilirsiniz.
4. `evren-yerel unsloth durum` sadece kayıtlı adres ve model bilgisini gösterir. Sunucu veya model değişirse kurulumu tekrarlayın ve yeni bir sohbet açın. Unsloth oturumları `~/Library/Application Support/Yörünge/evren-unsloth` altında ayrı tutulur. LM Studio bağlantınız için `evren-yerel` geçerlidir.

Anahtarı komuta, sohbete veya proje dosyalarına yazmayın. Yerel yardımcı onu macOS Anahtar Zinciri’nde **Yörünge · Unsloth** kaydıyla saklar. Kayıt yalnızca model seçimi tamamlanınca güncellenir. Anahtarı kaldırmak için bu kaydı Anahtar Zinciri Erişimi ile silebilir ve Unsloth tarafında iptal edebilirsiniz.

Kimlik doğrulamalı istekler yalnızca kaydedilen sunucunun `/v1/models` ve `/v1/chat/completions` yollarına gider. Yönlendirme reddedilir. HTTPS için geçerli ve güvenilen sertifika gerekir. **Yerel ağda düz HTTP kullanıldığında anahtar ve gönderilen içerik şifrelenmez.** Uygun olduğunda HTTPS veya güvenli bir tünel kullanın. Bu bağlantı, Yörünge tarafından doğrulanmış EVREN CLI sürümlerinde kullanılabilir.

## EVREN CLI ile LM Studio kullanma

**EVREN CLI · Yerel** seçeneği kurulu `~/.local/bin/evren` istemcisini çalıştırır. **Ayarlar → Bağlantılar** altında **Test et** ile LM Studio modellerini listeleyip sohbet modelini seçin. Masaüstündeki **EVREN CLI · Yerel** seçeneği LM Studio ile plan modunda çalışır. Terminalde CLI’nin kendi onay ekranlarını kullanmak için ilgili proje klasöründe aşağıdaki komutu çalıştırın.

```sh
evren-yerel
```

Tek soru sormak veya farklı bir model seçmek için modelin LM Studio kimliğini kullanın.

```sh
evren-yerel --mode plan --no-session -p "Bu projenin yapısını özetle."
evren-yerel -m "qwen/qwen4-35b-a3b"
```

Terminalde model önceliği `-m`, ardından `YORUNGE_LM_MODEL`, ardından `qwen/qwen4-35b-a3b` şeklindedir. Adres varsayılan olarak Yörünge’nin LM Studio ayarından alınır. Farklı bir sunucu için `YORUNGE_LM_ADDRESS` değişkenine özel IPv4 adresi ve portunu verebilirsiniz. Ayar yoksa `127.0.0.1:1234` kullanılır. Kimlik doğrulaması gerektiren LM Studio sunucuları desteklenmez.

- Başlatıcı yalnızca çalıştığı süre boyunca bu Mac’te `127.0.0.1` üzerinde geçici bir port açar. Kurulu EVREN CLI’nin belgelenmemiş `EVREN_API_BASE` ayarını yalnızca başlatılan süreçte kullanır. Model istekleri LM Studio’ya iletilir. Yönlendirmeler reddedilir, yerel bağlantı kimliği sunucuya aktarılmaz.
- Başlatıcı, ilk doğrulanan `0.2.0-alpha.9.3` paketini ve yerel uyum testinden geçen sonraki paketleri çalıştırır. Terminal komutunun kısayolu `~/.local/bin/evren-yerel` kurulu uygulamadaki `Contents/Resources/evren-yerel.py` dosyasına işaret eder. Gerekli sistem bileşeni `/usr/bin/python3` programıdır.
- Model listesi ve sohbet çağrıları desteklenir. CLI yerleşik bulut modellerini de listeleyebilir. Yerel bağlantı yalnızca seçilmiş modele istek gönderir. Modeli değiştirirken yeni komutta `-m` kullanın. EVREN bulut araçları, hesap, kredi ve kota servisleri yerel bağlantıda yoktur.
- CLI’nin terminal oturumları ve ayarları `~/Library/Application Support/Yörünge/evren-yerel` altında ayrı tutulur. Terminalde dosya, izin, oturum ve komut davranışlarını EVREN CLI yönetir. Özel proje ayarlarını ve komutları onaylamadan önce inceleyin. Terminaldeki araçlar ağ kullanabilir. Model çağrılarıyla ilgili kısıtlamalar, bu araçları çevrimdışı yapmaz.
- Normal `evren` komutu ve bulut hesabı ayarları korunur. Yerel kullanım için `evren login` gerekmez.

## LM Studio ve Yörünge’nin kendi ajanıyla başlama

1. LM Studio’da araç çağrısı destekleyen bir Qwen modeli yükleyip sunucuyu açın. Bu Mac için varsayılan adres `127.0.0.1:1234`. Uygulama, kuruluysa `~/.lmstudio/bin/lms` üzerinden bu Mac’teki sunucuyu başlatabilir. Başka bir makine için **Ayarlar → Bağlantılar** bölümüne güvenilir yerel ağdaki özel IPv4 adresini ve portunu girin.
2. **Ayarlar → Bağlantılar** bölümünde **LM Studio** seçin ve **Test et** ile modelleri listeleyin. Qwen modelleri listenin başında yer alır. Seçtiğiniz model ana ajan olur. Araçlar için modelin OpenAI biçiminde araç çağrısı üretmesi gerekir.
3. **Klasör seç** ile yalnızca üzerinde çalışılacak projeyi açın. **Ajan · Onaylı** varsayılan moddur. Klasör seçmeden soru sorabilir ve yardımcı çağırabilirsiniz. Dosyalar ve terminal için klasör gerekir.
4. **İki yardımcı çağır** veya **Dosya oluştur** bir taslak hazırlar. Düzenleyip Return ile gönderin. Shift + Return yeni satır açar. ⌘N yeni sohbet başlatır. Klasör veya bağlantı değiştiğinde ayrı bir sohbet açılır.

İlk denemeyi boş bir klasörde yapabilirsiniz.

> İki yardımcı çağır. Biri küçük bir Python örneği tasarlasın, diğeri nasıl test edileceğini düşünsün. Bulgularını birleştir. merhaba.py dosyasını oluşturmayı öner, ardından python3 merhaba.py komutuyla doğrula.

## Doğrudan LM Studio modunda yetkiler ve onaylar

- Ana ajan gerektiğinde aynı sunucu ve modeli kullanan, kendi konuşma bağlamları olan yardımcılar başlatır. Bir istekte en fazla dört yardımcı çalışabilir. Aynı turda ikisi eşzamanlı çağrılabilir. Sunucu bu istekleri sıraya alabilir. Yardımcılar yalnızca proje dosyalarını listeleyebilir, okuyabilir, arayabilir ve rapor sunabilir. Başka bir yardımcı çağıramazlar.
- Ana ajan ve yardımcılar seçilen klasördeki izin verilen metinleri ek onay almadan okuyabilir. Sohbet içindeki işlem satırlarına tıklayarak yardımcı raporlarını, dosya farklarını ve komut çıktılarını inceleyebilirsiniz.
- **Değişikliği uygula** gösterilen tek dosya önerisini onaylar. **Bir kez çalıştır** görünen kabuk komutunun tamamını onaylar. Bir komut birden fazla işlem yapabilir, proje içinde dosyaları değiştirebilir veya silebilir. Özellikle betik ve derleme komutlarının neler yapacağını kontrol edin.
- **Reddet** o adımı iptal eder ve aynı isteğin geri kalanında yazma ve terminali kapatır. **Görevi durdur** kalan işi keser. Önceden uygulanmış değişiklikler korunur. Manuel onay hiçbir zaman kalıcı olarak kaydedilmez.
- **Salt okunur** yalnızca listeleme, metin okuma ve arama sunar. Yazma, komut ve yardımcı çağrıları kapatılır.

## Yerel çalışma sınırları

- `create_file` var olan dosyanın üzerine yazmaz. Eksik alt klasörler onayla birlikte oluşturulur. `edit_file` yalnızca tek yerde bulunan metni değiştirir. Dosya kimliği, içerik, düzenleme zamanı, izinler ve üst dizinler kaydetmeden önce tekrar kontrol edilir. Sembolik bağlantılar ve birden fazla sabit bağlantısı olan dosyalar desteklenmez.
- Metin dosyaları UTF-8 ve en fazla 256 KiB olmalıdır. Yazma çağrısının JSON girdisi en fazla 32 KiB, fark önizlemesi en fazla 600 satır ve 48 KiB olabilir. Daha büyük değişiklikleri küçük adımlara bölün.
- `run_command` ile [Güvenli terminal](#güvenli-terminal) kapsamında otomatik yapılan okumalar kabuk açmaz. Elle onayladığınız komutlar seçilen klasörde etkileşimsiz `/bin/sh` ile çalışır. Ağ, sudo ve proje dışına yazma kısıtlanır. Her kabuk komutuna özel geçici bir çalışma alanı verilir. Süre sınırı 60 saniye, yakalanan çıktı sınırı 8 KiB’tır. Modele iletilen araç çıktısı ayrıca kısaltılabilir. Bazı derleyiciler, ağ gerektiren paket kurulumları veya servisler çalışmayabilir. macOS koruma profili yüklenemezse korumasız çalıştırma yapılmaz.
- Doğrudan Yörünge ajanı toplam araç sayısını sınırlamaz. Doğrudan ajan modunda Qwen4’e yanıt süresini kısaltmak için `reasoning_effort=low` gönderir.

## Bağlantılar ve gizlilik

**LM Studio** bağlantısında Yörünge’nin `yorunge-local` programı model listesi için `GET /v1/models`, yanıt için `POST /v1/chat/completions` kullanır. Otomatik yönlendirme veya EVREN’e geçiş yapmaz. Kimlik doğrulamalı LM Studio sunucuları bu sürümde desteklenmez.

Yerel ağdaki LM Studio bağlantıları için sohbet başına izin istenir. İletiler, okunan dosya içerikleri, yardımcı raporları ve komut çıktıları seçtiğiniz LM Studio sunucusuna **şifrelenmemiş HTTP** üzerinden iletilebilir. Yalnızca güvenilir ağları ve paylaşılabilir proje klasörlerini kullanın. Hassas dosya ve çıktı filtreleri her sırrı tespit edemez.

**EVREN CLI · Bulut** ayrı bir çevrimiçi bağlantıdır. [EVREN CLI](https://evrencli.github.io/tr/) istemcisinin `~/.local/bin/evren` konumunda olması beklenir. Bu Mac’te kontrol edilen sürüm `0.2.0-alpha.9.3`. İsterseniz Terminal’de `evren login` çalıştırıp uygulamada **İnternetten model listesini al** düğmesine basın. Anahtarı sohbet alanına yazmayın. İstemler ve proje içeriği EVREN hizmetine gönderilebilir ve kredi harcanabilir. Bu bağlantı plan modunu, sekiz tur sınırını, JSON olay akışını ve `--no-session` seçeneğini kullanır.

Yörünge sunucu adresini uygulama tercihlerine kaydeder. Masaüstü profili, görünen sohbet metinleri ve etkinse sınırlı görev notları `~/Library/Application Support/Yörünge/Profil/library.json` dosyasında kullanıcıya özel izinlerle saklanır. Ek uygulama şifrelemesi yoktur. Ham araç ayrıntıları, işlem onayları, bağlantı anahtarları ve ham hata kayıtları arşive eklenmez. Kullanıcı veya model bir sırrı sohbet metnine yazarsa metinle birlikte kaydedilebilir. Tam taşınan iletiler için üst sınır sekiz başarılı tur ve toplam 22.000 karakterdir. Otomatik sıkıştırmada ayrıca eski turlardan kısa alıntılar eklenebilir. Ayrı bir telemetri hizmetine veri gönderilmez. Sunucunun kendi kayıt ayarları ayrıca geçerlidir.

## Kişisel Hafıza Merkezi

Kenar çubuğundan **Kişisel Hafıza Merkezi**’ni açın (⇧⌘H). **Hafızayı aç** ile mevcut arşive erişin. İlk aktarım için **ZIP seç** ile bu Mac’e bağlı bir diskteki ChatGPT dışa aktarımını seçin. ZIP, kökünde tek bir `conversations.json` içermeli. Python 3, macOS Command Line Tools ile sağlanır.

Başlık ve mesajlarda Türkçe sözcük başlarına göre arama yapılır. Birden çok sözcüğü aynı başlıkta veya aynı mesajda arar. Sohbetler son güncelleme sırasına göre 30’ar gösterilir. Bir sohbete tıkladığınızda **Eşleşmeye git** ile son eşleşen mesaja dönebilirsiniz. **Arşivlenmiş** yalnızca kaynakta arşivlenmiş olanları gösterir.

- Kayıtlar, seçili konuşma dalındaki kullanıcı ve asistan metinleriyle mevcut ses dökümlerini içerir. Okunabilir metni olmayan sohbetlerin başlıkları korunur. Gizli iletiler, diğer dallar, araç çıktıları ve ek dosyalar aktarılmaz. Silinmiş veya hatırlanmaması işaretlenmiş sohbetler atlanır. Eski iletiler hiçbir işlem başlatmaz.
- Bu arşiv normal sohbetlerden bağımsızdır. Yörünge’nin otomatik hatırlamasına, model veya araç isteklerine, metriklerine ve proje aramasına katılmaz. Okuma ve arama için internet, sohbet modeli ve embedding sunucusu kullanılmaz.
- Sohbetler ve SQLite FTS5 dizini yalnızca bellekte açılır. Kalıcı dosya `~/Library/Application Support/Yörünge/KisiselHafiza/history.yvault` konumundadır. Uygulama dosyayı AES-256-GCM ile şifreler ve rastgele anahtarı bu Mac’in Anahtar Zinciri’ne kaydeder. Projedeki Git deposu ve uygulama paketleri kişisel arşivi içermez.
- **Kilitle**, pencereyi kapatma ve uyku, görüntüleme oturumunu sonlandırır. Ayrı uygulama parolası yoktur. Mac oturumunuzu kullanabilen biri Anahtar Zinciri izin veriyorsa arşivi yeniden açabilir. Yeni uygulama imzası için macOS anahtar erişimi isteyebilir.
- **Yeni ZIP seç** yalnızca onayınızla mevcut kişisel arşivin yerini alır. Arşivler birleştirilmez. Yeni dosya doğrulanana kadar eski kayıt korunur. Kaynak ZIP’e dokunulmaz. Kaynak ZIP şifresizse onu güvenli bir konumda saklayın. Anahtarı kaybederseniz yeniden aktarım için ZIP gerekir.

### ChatGPT arşivi için yerel ön kontrol

ZIP'i proje klasörünün dışında tutun. Proje kökünden aşağıdaki komutu çalıştırırken örnek yolu kendi diskinizdeki ZIP'in yoluyla değiştirin.

```sh
/usr/bin/python3 -I -B Scripts/chat_archive_check.py "/Volumes/Disk/Arsiv/sohbetler.zip"
```

Bu komut yalnızca sayısal bir özet verir. ZIP'in kökündeki tek `conversations.json` girdisini okur. Dosya çıkarmaz, Yörünge'nin sohbetlerine yazmaz, modele bağlanmaz. İsteğe bağlı `--benchmark` seçeneği metinleri ve başlıkları geçici bir bellek içi SQLite veritabanında toplar, sekiz sözcük aramasını ölçer ve veritabanını kapatır. Ölçüm disk ve arayüz sürelerini içermez.

Kontrol, her sohbetin seçili son iletisinden başlayarak üst iletileri izler. Kullanıcı ve asistanın metinlerini ve mevcut ses dökümlerini sayar. Diğer dalları, eksik bağlantıları ve eşleşmeyen mesaj dizilerini ayrı bildirir. Ekleri açmaz, sesleri yeniden yazıya dökmez, eksik mesaj üretmez. Deneme sınırları açılmış JSON için 512 MiB ve tek sohbet için 16.777.216 karakterdir.

Git dışlama kuralları yaygın dışa aktarım ve veritabanı adlarını kapsar. Zorla eklenen, yeniden adlandırılan veya önceden izlenen içeriklere karşı koruma sağlamaz. Gerçek sohbetleri test verisi olarak kullanmayın.

## Derleme ve test

Apple Command Line Tools ve Python 3 ile proje dizininde çalıştırın. Uygulama yerel kullanım için ad hoc imzalanır.

```sh
./build.sh
./test.sh
```

### İsteğe bağlı derleme arşivi

Derleme varsayılan olarak yalnızca yerel uygulamayı oluşturur. ZIP yedeği için bağlı diskte `Backup/Archives` klasörünü oluşturun. `YORUNGE_VOLUME` ortam değişkenine diskin bağlandığı mutlak yolu, `YORUNGE_VOLUME_UUID` değişkenine disk kimliğini atayın ve `YORUNGE_ARCHIVE=1 ./build.sh` çalıştırın. Disk kimliğini depoya eklemeyin.

Betik bağlı diskin yolunu ve kimliğini doğrular. Disk yoksa paketler `build/.arsiv-kuyrugu` altında bekler. Bu klasörü silmeyin. Aynı ortam değişkenleriyle `/usr/bin/python3 -I -B archive_build.py` çalıştırarak aktarımı tekrar deneyebilirsiniz.

### Testler

Testler geçici dizinleri, macOS korumalı terminalini ve yalnızca bu Mac’te dinleyen deneme sunucularını kullanır. Gerçek Qwen veya EVREN hesabı gerektirmez.

Kurulu Claude Code ve Codex CLI ile ek doğrulama yapmak için aşağıdaki komutu kullanabilirsiniz. Bu test geçici bir model yardımcısıyla uzun Türkçe metni, görselin son iletiyle eşleşmesini, araç onayını, hatalı karar kimliğini ve beklerken iptali sınar.

```sh
/usr/bin/python3 -I -B Tests/ExternalCLIBridgeTests.py --live-cli
```

Kurulu EVREN CLI ile 130 saniyeye yayılan bir araç yanıtını ayrıca sınamak için ana testlerden sonra şu komutu çalıştırabilirsiniz. Bu deneme tek bir onay isteği bekler, işlemi reddeder ve dosyanın oluşmadığını kontrol eder.

```sh
/usr/bin/python3 -I -B Tests/EvrenAgentIntegration.py 'build/Yörünge.app/Contents/MacOS/yorunge-local' --long-tool
```

## Yörünge’nin yerel JSON komut satırı

```sh
helper="$HOME/Applications/Yörünge.app/Contents/MacOS/yorunge-local"
"$helper" models 127.0.0.1:1234
printf '%s' '{"server":"127.0.0.1:1234","model":"MODEL_ID","messages":[{"role":"user","content":"Merhaba"}]}' | "$helper"
```

`MODEL_ID` yerine sunucudaki modelin kimliğini girin. Standart girdiyle tek istek gönderildiğinde isteğe bağlı `root` alanı proje yolunu belirtir ve yalnızca okuma araçlarını açar.

Masaüstü istemcisi `--interactive` ile satır başına bir JSON nesnesi gönderir. İlk istek `"agent":true` içerirse ajan modu açılır. `approval` olayındaki klasörü, yolu ve önizlemeyi kullanıcıya gösterin. Açık bir kullanıcı kararı geldiğinde aynı girdi kanalına tek kullanımlık kimlikle `{"type":"decision","id":"OLAY_KİMLİĞİ","allow":false}` biçiminde yanıt verin. Kararı modelden veya komut çıktısından üretmeyin. Eksik, yanlış veya eski kimlikte görev durur.

## Lisans

Yörünge, [MIT Lisansı](LICENSE) kapsamında yayımlanır. Yazılımı kullanabilir, değiştirebilir ve ticari amaçlarla dağıtabilirsiniz. Kopyalarda veya yazılımın önemli bölümlerinde telif ve izin bildirimlerini koruyun.

Paketle gelen üçüncü taraf becerilerin telif ve lisans bildirimleri [Yetenek/LICENSES.txt](Yetenek/LICENSES.txt) dosyasındadır.
