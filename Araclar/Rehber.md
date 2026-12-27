# Yörünge 0.30 · 68 yerel araç

**⇧⌘U** ile Araçlar penceresini aç. Bir aracı seç, **Örneği dene** ile hesabı gör ve değerleri değiştir. Kişisel HTML uygulamalarını **Araç ekle** ile kaydet.

Sohbette ihtiyacını kendi sözlerinle anlatabilirsin. Ajan uygun aracı seçebilir. Aşağıdaki kısa örnekler aracı model beklemeden açar. Sayılar temsili, oyun oranları ve fiyatlar dâhil tüm değerleri sen belirliyorsun.

## Temel araçlar

| Araç | İşlev | Sohbette dene |
| --- | --- | --- |
| Hesap Makinesi | Dört işlem, parantez ve yüzde hesabı yapar. | `1250’nin %18’i kaç?` |
| Metin Ölçer | Kelime, karakter ve satırları sayar. | `Metin ölçeri aç` |

## Oyun

| Araç | İşlev | Sohbette dene |
| --- | --- | --- |
| Drop olasılığı | En az bir kez eşya düşme ihtimalini ve beklenen adedi bulur. | `Drop olasılığı 0,05 2000` |
| Hedef şans için deneme | En az bir başarı için gereken en az deneme sayısını hesaplar. | `Hedef şans için deneme 0,15 90` |
| Ragnarok Zelstar bütçesi | Hedef şans için paket bedelini ve NPC ücretini ayrı hesaplar. | `Ragnarok Zelstar bütçesi aç` |
| Job Essence havuzu | Aynı atışta birbirini dışlayan istenen Essence seçeneklerinin toplam şansını bulur. | `Job Essence havuzu aç` |
| Farm ve ganimet verimi | Bir oyun oturumunun saatlik net Zeny, av ve ganimet hızını bulur. | `Farm ve ganimet verimi 45 600 120 750000 90000` |
| Vending kârı | Ragnarok satış kârı, komisyon ve başabaş fiyatını hesaplar. | `Vending kârı 30 900 1500 3 500` |
| Auto Hunt stok süresi | Gözlenen tüketimle iksir veya mühimmatın ne kadar dayanacağını bulur. | `Auto Hunt stok süresi 850 50 120 30` |
| Seviye için XP | Mevcut hızla XP hedefine kalan oyun süresini hesaplar. | `Seviye için XP 350000 1000000 52000 15` |
| Ekipman yükseltme zinciri | Her başarısızlıkta sıfıra dönen yükseltmenin beklenen maliyetini bulur. | `Ekipman yükseltme zinciri aç` |
| DPS ve hedef süresi | Ölçülmüş hasardan aktif ve genel DPS ile hedef süresini bulur. | `DPS ve hedef süresi 1800000 60 15 6000000` |
| Parti ganimet paylaşımı | Ortak masrafı çıkarır, kalan tam Zeny tutarını kayıpsız ve eşit dağıtır. | `Parti ganimet paylaşımı 1000000 50000 6` |
| CRETA boşta balık geliri | CRETA için boşta avı süre ve çanta sınırlarıyla tahmin eder. | `CRETA boşta balık geliri 12 50 600 480 1500 35` |
| CRETA koleksiyon eşiği | Toplam ve bölge av eşiğine kalan aktif süreyi birlikte tahmin eder. | `CRETA koleksiyon eşiği 600 1000 80 200 10 25` |
| Kritik ve isabet hasarı | İsabet ve kritik şansına göre saldırı başına ortalama hasarı ve DPS değerini bulur. | `Kritik ve isabet hasarı 850 90 25 1,5 2` |
| Üretmek mi satın almak mı | Tarif başarısına göre beklenen birim maliyeti pazarla karşılaştırır. | `Üretmek mi satın almak mı 45000 5000 80 5 15000` |
| Boss doğma aralığı | Kesim saatine göre boss için en erken ve en geç doğma saatini bulur. | `Boss doğma aralığı aç` |

## Stüdyo ve yapay zekâ

| Araç | İşlev | Sohbette dene |
| --- | --- | --- |
| Model Belleği | Model ağırlıklarının yaklaşık RAM ve VRAM boyutunu hesaplar. | `Model Belleği 35 4,5` |
| KV Önbelleği | Standart attention için KV önbellek boyutunu tahmin eder. | `KV Önbelleği 32 8 128 32768 2` |
| Token Süresi | Yerel modelin kaç saniyede yanıt üreteceğini tahmin eder. | `Token Süresi 1312 57,4` |
| Bağlam Bütçesi | Modelde kalan token alanını ve sığabilecek ek metni hesaplar. | `Bağlam Bütçesi 131072 37622 8192 2048` |
| Model Hız Karşılaştırması | İki üretim hızını aynı çıktı için kıyaslar. | `Model Hız Karşılaştırması 24 57,4 4096` |
| Video Bit Hızı | Hedef MB sınırına sığmak için ortalama video bitrate değerini tahmin eder. | `Video Bit Hızı 25 60 192 3` |
| Video Boyutu | Video ve ses akışının kaplayacağı alanı tahmin eder. | `Video Boyutu 13 12 192` |
| Kare Sayısı | Video ya da animasyon süresini kare sayısına çevirir. | `Kare Sayısı 13 24` |
| Montaj Süresi | Klip sürelerini toplar, bitişik kliplerin geçiş çakışmasını düşer. | `Montaj Süresi aç` |
| Oynatma Hızı | Hız çarpanıyla yeni süreyi ve ağır çekimde gereken kaynak fps değerini hesaplar. | `Oynatma Hızı 13 0,25 24` |
| En Boy Oranı | Görüntü oranını bulur, yeni genişliğe göre yüksekliği hesaplar. | `En Boy Oranı 1920 1080 1280` |
| Kırpma Planı | Görselden hedef oranda merkez kırpımı için piksel sınırlarını verir. | `Kırpma Planı 1920 1080 9 16` |
| Renk Paleti | HEX kodunu RGB ve ters renge çevirir, açık ve koyu tonlar oluşturur. | `Renk Paleti aç` |
| Renk Kontrastı | İki opak HEX rengin bağıl parlaklık oranını hesaplar. | `Renk Kontrastı aç` |
| Aktarım Süresi | Bir dosyanın sabit hızla taşınma süresini tahmin eder. | `Aktarım Süresi 21 100` |
| Ham Ses Boyutu | Sıkıştırılmamış ses kaydının ham boyutunu bulur. | `Ham Ses Boyutu 13 48000 24 2` |

## Günlük

| Araç | İşlev | Sohbette dene |
| --- | --- | --- |
| KDV Hesabı | Verilen oranla KDV ekler veya dahil tutardan KDV ayırır. | `KDV Hesabı 1500 12,5` |
| İndirim Zinciri | Peş peşe indirimlerin son fiyatını ve toplam tasarrufu bulur. | `İndirim Zinciri aç` |
| Bir Sayının Yüzdesi | Bir sayının verilen yüzdesini, eklenmiş ve çıkarılmış değerleri bulur. | `Bir Sayının Yüzdesi 840 7,5` |
| Yüzde Değişim | İki değer arasındaki farkı, artışı veya düşüşü başlangıca göre hesaplar. | `Yüzde Değişim 480 540` |
| Doğru ve Ters Orantı | İlk miktar ve karşılığından yeni karşılığı hesaplar. | `Doğru ve Ters Orantı aç` |
| Hesabı Paylaş | Adisyonu istenen bahşişle kişi sayısına böler, artan kuruşları dağıtır. | `Hesabı Paylaş 428,50 3 8` |
| Tarifi Ölçekle | Yemek tarifini yeni porsiyon sayısına uyarlar. | `Tarifi Ölçekle aç` |
| Yolculuk Yakıt Gideri | Yol mesafesi, tüketim ve litre fiyatıyla yakıt ihtiyacını ve masrafı bulur. | `Yolculuk Yakıt Gideri 320 6,5 45` |
| Sayıların Özeti | Sayı listesinin toplamını, ortalamasını, medyanını ve standart sapmasını hesaplar. | `Sayıların Özeti aç` |
| İki Tarih Arası | İki tarih arasındaki günleri, haftaları ve hafta içlerini sayar. | `İki Tarih Arası aç` |
| Yaş Hesabı | Belirli bir tarihteki yaşı yıl, ay ve gün olarak hesaplar. | `Yaş Hesabı aç` |
| Tarihe Gün Ekle | Bir tarihten belirtilen gün kadar ileri veya geri gider. | `Tarihe Gün Ekle aç` |
| Saat Farkı | İki saat arasındaki süreyi gece yarısını da dikkate alarak hesaplar. | `Saat Farkı aç` |
| Uzunluk Dönüştürücü | Uzunluk Dönüştürücü ile iki birim arasında çeviri yapar. | `Uzunluk Dönüştürücü aç` |
| Kütle Dönüştürücü | Kütle Dönüştürücü ile iki birim arasında çeviri yapar. | `Kütle Dönüştürücü aç` |
| Hacim Dönüştürücü | Hacim Dönüştürücü ile iki birim arasında çeviri yapar. | `Hacim Dönüştürücü aç` |
| Sıcaklık Dönüştürücü | Sıcaklık Dönüştürücü ile iki birim arasında çeviri yapar. | `Sıcaklık Dönüştürücü aç` |
| Zemin Kaplama Hesabı | Dikdörtgen zeminin alanını ve gerekli tam paket sayısını bulur. | `Zemin Kaplama Hesabı 4 5 1,8 10` |

## Yazılım ve metin

| Araç | İşlev | Sohbette dene |
| --- | --- | --- |
| JSON Düzenleyici | JSON metnini girintili veya tek satırlık biçime getirir. | `JSON Düzenleyici aç` |
| CSV’den JSON’a | Başlıklı tabloyu JSON nesne dizisine çevirir. | `CSV’den JSON’a aç` |
| JSON’dan CSV’ye | Düz JSON nesnelerinden başlıklı CSV üretir. | `JSON’dan CSV’ye aç` |
| URL Bileşeni Kodlayıcı | Tek URL bileşenine yüzde kodlaması uygular veya kodlamayı çözer. | `URL Bileşeni Kodlayıcı aç` |
| UTF-8 Base64 Dönüştürücü | UTF-8 metnini standart Base64 biçimine çevirir veya geri çözer. | `UTF-8 Base64 Dönüştürücü aç` |
| Unix Zaman Dönüştürücü | Unix saniyesi, milisaniyesi ve UTC tarihi arasında dönüşüm yapar. | `Unix Zaman Dönüştürücü aç` |
| Sayı Tabanı Dönüştürücü | Tam sayıları 2 ile 36 arasındaki tabanlarda dönüştürür. | `Sayı Tabanı Dönüştürücü aç` |
| Türkçe Bağlantı Adı | Türkçe başlıktan kısa ve okunabilir bağlantı adı üretir. | `Türkçe Bağlantı Adı aç` |
| Değişken Adı Dönüştürücü | Değişken veya sınıf adını farklı yazım biçimlerine çevirir. | `Değişken Adı Dönüştürücü aç` |
| Satır Karşılaştırma | İki metnin eklenen ve silinen satırlarını sıra ve tekrarları koruyarak gösterir. | `Satır Karşılaştırma aç` |
| Satırları Tekilleştir ve Sırala | Yinelenen satırları kaldırır ve isteğe göre Türkçe sıralar. | `Satırları Tekilleştir ve Sırala aç` |
| Türkçe Harf Dönüşümü | Türkçe i, İ, ı ve I kurallarına göre harf büyüklüğünü değiştirir. | `Türkçe Harf Dönüşümü aç` |
| Kelime Sıklığı | Metinde en çok geçen sözcükleri tekrar sayılarıyla sıralar. | `Kelime Sıklığı aç` |
| Düz Metinde Bul ve Değiştir | Harf büyüklüğünü gözeterek eşleşen tüm metinleri değiştirir. | `Düz Metinde Bul ve Değiştir aç` |
| Unicode Kod Noktaları | Metni U+ kod noktalarına dönüştürür veya kodlardan metin üretir. | `Unicode Kod Noktaları aç` |
| Kod Girintisi Düzenleyici | Satır başlarındaki sekme ve boşlukları aynı görsel genişlikte dönüştürür. | `Kod Girintisi Düzenleyici aç` |
