# Isobar: Basınç ve Baş Ağrısı Uyarısı (iOS) - Tasarım

> Çalışma adı **Isobar** (eşit basınç çizgisi). App Store'daki ad ASO için: **Barometer: Pressure Headache**, alt başlık **Migraine & Sinus Weather Alert**. Tarih: 2026-12-08.

## 1. Niyet ve neden

ABD App Store'da, kendi kendine ayda ~100 $ (≈40 aktif abone) getirecek bir uygulama. RespectASO taramasında (Aralık 2026, ABD) bu kelime ailesi zayıf rekabetle öne çıktı:

| Kelime | Popülerlik | Zorluk | Not |
|---|---|---|---|
| barometer | 49 | 41 | 1. sıra 9.8K, kalan ilk 10'un 7'si <1K değerlendirme |
| migraine | 44 | 39 | Migraine Buddy 43K; sonrakiler 3K, 298 |
| barometric pressure | 43 | 42 | |
| sinus headache | 38 | 15 | ciddi rakip yok |
| pressure headache | 31 | 20 | en alakalı uygulamada 5 değerlendirme |

(Popülerlik RespectASO'nun kendi tahmini, Apple'ın resmi verisi değil. Ham veri: `research/aso.jsonl`.)

**Boşluk:** Barometre uygulamaları yalnızca ibre gösteriyor; Migraine Buddy bir ağrı günlüğü. "Basınç düşecek, senin için riskli" diye önceden uyaran, kişiye göre öğrenen, iyi tasarlanmış bir ABD uygulaması yok.

**Tek cümle:** Önümüzdeki 48 saatin hava basıncını izler, ani düşüşlerden önce seni uyarır; ağrılarını kaydettikçe senin kişisel basınç eşiğini öğrenir.

**Kimin için:** Hava değişince başı ağrıyan (migren, sinüs, gerilim tipi) ABD'li yetişkinler; "barometer" arayan meraklılar da ikinci kitle.

## 2. Hedefler, hedef dışı, anti-hedefler

**Hedefler (v1)**
- Konumdan 48 saatlik saatlik basınç tahmini + 24 saatlik geçmiş, grafik ve risk seviyesi.
- Riskli basınç düşüşünden önce yerel bildirim (uygulama açılmasa da).
- Tek dokunuşla ağrı kaydı (geriye dönük de), kişisel eşik öğrenme.
- Ana ekran ve kilit ekranı widget'ları.
- Abonelik (StoreKit 2) ile Pro.
- Telefonun basınç sensörüyle canlı "barometre" kartı ("barometer" arayanlar için).

**Hedef dışı (v1'de yok)**
- Sunucu, hesap, giriş, bulut senkronu. (Kullanıcı kararı: ekstra sunucu yok.)
- Apple Health, Apple Watch, diğer tetikleyiciler (uyku, yiyecek, ilaç takibi), Android.
- Yerelleştirme: v1 yalnızca İngilizce (ABD pazarı).
- Reklam, analitik SDK'sı, üçüncü parti kütüphane.

**Anti-hedefler (çalışsa bile başarısızlık sayılır)**
- Tıbbi iddia: "migreni tahmin eder/önler/teşhis eder" gibi metin. Dil: "pressure change alert", "track your triggers". Ayarlarda ve ilk açılışta "Not medical advice" notu. (App Review 1.4.1)
- Konum veya sağlık verisinin cihazdan çıkması (WeatherKit isteği hariç; o Apple'a gider, kimliksiz).
- Sürekli bildirim yağdırmak. Varsayılan: riskli pencere başına en fazla 1 uyarı, günde en fazla 2.
- Genel "ayarlar listesi" gibi görünen şablon arayüz.

## 3. Kısıtlar

- Native Swift 6 + SwiftUI, Xcode 27.2. **Minimum iOS 18** (SwiftData, Swift Charts, StoreKit 2, interaktif widget'lar; geniş kullanıcı tabanı).
- **WeatherKit** zorunlu: ücretli Apple Developer hesabında App ID'ye WeatherKit capability + App Service'te WeatherKit etkin olmalı. Yetki yoksa simülatörde tahmin gelmez; geliştirmede sahte veri kaynağı (`MockWeatherSource`) ile çalışılır. WeatherKit kullanılırken Apple Weather atıf logosu ve yasal bağlantı gösterilmeli (zorunlu).
- WeatherKit ücretsiz kota: ayda 500 bin çağrı. Çağrıları önbellekle: aynı ~1 km ızgara noktası için 60 dk'dan sık istek yok.
- Sunucu yok → bildirimler cihazda planlanan **yerel bildirimler**dir. iOS arka plan yenilemesini garanti etmez; 48 saatlik ileri planlama bu boşluğu kapatır.
- Konum: yalnızca "While Using" izni. Konum her ön plana gelişte güncellenir, ~1 km'ye yuvarlanıp App Group'a yazılır; widget ve arka plan görevi bu kayıtlı konumu kullanır. İzin verilmezse şehir arama (CLGeocoder) ile elle konum.
- Proje dosyası **XcodeGen** ile üretilir (`project.yml`). Makinede Homebrew yok; XcodeGen'in resmi GitHub sürüm ikilisi `tools/` altına indirilir.
- Bundle ID'ler yer tutucu: `com.isobar.app`, widget `com.isobar.app.widgets`, App Group `group.com.isobar.app`. Team ID imzalama sırasında girilecek.

## 4. Yaklaşımlar

1. **Her şey cihazda (SEÇİLDİ).** BGAppRefreshTask + ön plan + widget yenilemesi tahmini tazeler; riskli pencereler için yerel bildirimler 48 saat ileriye planlanır. Artı: sunucu/maliyet yok, gizlilik güçlü, "kendi kendine çalışan" hedefe uygun. Eksi: kullanıcı uygulamayı günlerce açmazsa uyarı eski tahmine dayanabilir.
2. **Sunucudan push.** Sunucu her kullanıcının konumunu izler, APNs ile bildirir. Artı: güvenilir. Eksi: sunucu maliyeti/bakımı, konumun sunucuya gitmesi, gizlilik yükü. Reddedildi (kullanıcı: "ekstra sunucuya gerek yok").
3. *(Değerlendirilip elendi)* Ücretsiz Open-Meteo API: ücretsiz katmanı ticari kullanıma kapalı; WeatherKit zaten üyelikte var.

## 5. Kullanıcının verdiği kararlar

- Abonelik: **2.99 $/ay** veya **19.99 $/yıl**, her ikisinde **7 gün ücretsiz deneme**.
- **Widget** olacak.
- Mimari: 1. yaklaşım, sunucu yok, sadece konum izni.
- Uygulama fikri ve ASO açısı (bkz. 1).

## 6. Ürün

### 6.1 Ücretsiz / Pro ayrımı (benim kararım, düzeltilebilir)

| Özellik | Ücretsiz | Pro |
|---|---|---|
| Şu anki basınç, trend oku, canlı sensör kartı | ✓ | ✓ |
| Grafik | 24 saat ileri | 48 saat ileri + 7 gün geçmiş |
| Risk seviyesi | genel eşiklerle | kişisel eşikle |
| Bildirim | genel uyarı, yalnızca "High" | kişisel eşik, öne alma süresi ayarı, sabah özeti |
| Ağrı kaydı | son 14 gün görünür, kayıt sınırsız | tüm geçmiş + "basınçla ilişkin" raporu |
| Widget | küçük ana ekran | tüm boyutlar + kilit ekranı |

Ücretsiz kayıtlar silinmez; Pro'ya geçince tüm geçmiş ve kişisel eşik hemen açılır (öğrenme ücretsizken de arka planda yapılır; bu ödeme anında değer gösterir).

### 6.2 Ekranlar

**Ana ekran (Today)** - tek kaydırılabilir sayfa:
```
┌───────────────────────────────┐
│ Austin, TX              ⚙︎     │
│                               │
│  29.84 inHg  ↓ falling        │  ← büyük, tabular rakam
│  ● MODERATE RISK              │  ← risk rozeti (renk + metin)
│  Drop of 0.21 inHg expected   │
│  Tue 2 PM – 8 PM              │
│                               │
│  ╭─ 48h pressure ───────────╮ │  ← Swift Charts; riskli pencere
│  │ ‾‾‾\__      __/‾‾        │ │    tonlu bant; "now" çizgisi;
│  │  ▒▒▒▒▒▒                  │ │    ağrı kayıtları nokta olarak
│  ╰──────────────────────────╯ │
│                               │
│  [  + Log headache  ]         │  ← başparmak bölgesinde
│                               │
│  Your threshold: 0.15 inHg/12h│  (Pro; ücretsizde kilitli önizleme)
│  Barometer (sensor) 1008.6 hPa│  ← CMAltimeter canlı
│                Weather | Legal│  ← Apple Weather atfı
└───────────────────────────────┘
```

**Ağrı kaydı sayfası (sheet):** Varsayılan zaman "şimdi", geriye kaydırılabilir (en fazla 7 gün). Şiddet: Mild / Moderate / Severe. Tür (isteğe bağlı): Migraine / Sinus / Tension / Other. Not alanı. "Save" tek dokunuş; şiddet seçmeden kaydedilebilir (varsayılan Moderate).

**Geçmiş (History):** Kayıt listesi + her kaydın 24 saat öncesindeki basınç değişimi. Pro: "Insights" kartı ("Ağrılarının %70'i, 12 saatte 4 hPa'dan fazla düşüşten sonra başladı").

**Ayarlar:** Birim (inHg varsayılan / hPa / mb / mmHg), bildirimler (açık/kapalı, öne alma süresi: 1/3/6 sa (Pro), sabah özeti saati (Pro), sessiz saatler 22:00–07:00 varsayılan), konum (mevcut / şehir ara), abonelik yönetimi + satın almaları geri yükle, "Not medical advice" metni, gizlilik politikası, kullanım şartları (EULA) bağlantıları.

**İlk açılış (4 adım):** (1) Ne yapar: "Pressure drops can trigger headaches. Isobar warns you before they happen." (2) Hangi ağrıyı yaşıyorsun (çoklu seçim; ayar olarak saklanır) (3) Konum izni gerekçesiyle (4) Bildirim izni → paywall (kapatılabilir, deneme vurgulu) → Today.

**Paywall:** Yıllık varsayılan seçili ("7 days free, then $19.99/year"); aylık alternatif. Apple kuralları: fiyat, süre, otomatik yenileme metni, Restore, Terms, Privacy görünür. Kapatma düğmesi gecikmesiz.

### 6.3 Widget'lar

- **Küçük (ücretsiz):** basınç + trend oku + risk rozeti.
- **Orta (Pro):** 24 saat mini grafik + sıradaki riskli pencere.
- **Kilit ekranı dairesel (Pro):** risk göstergesi (gauge).
- **Kilit ekranı dikdörtgen (Pro):** "↓ Drop Tue 2 PM · Moderate".
- Pro değilse Pro widget'ları bulanık önizleme + "Unlock with Pro".
- Widget yalnızca App Group'taki önbelleğe alınmış tahmini okur, kendisi ağ çağrısı yapmaz (bkz. 12.1). Zaman çizelgesi saatlik girişler, önbellekteki tahmin bitene kadar ileri.
- Orta widget'ta "Log headache" düğmesi + Kontrol Merkezi kontrolü (bkz. 12.6).

## 7. Hesaplar (önce test, sonra kod)

Tüm mantık saf Swift paketinde (`IsobarCore`), UI'dan bağımsız, birim testli. Basınç içeride **hPa, deniz seviyesine indirgenmiş** (WeatherKit `pressure`) olarak tutulur; birim dönüşümü yalnızca gösterimde. Sensör değeri (istasyon basıncı) ayrı tutulur, risk hesabına girmez (yükseklikle oynar).

### 7.1 Düşüş ölçüsü
Saatlik seriden her t anı için: `drop_w(t) = max(p[s]) − p[t]`, `s ∈ [t−w, t]`, pencereler w = 3, 6, 12, 24 saat. Yalnızca düşüş sayılır (yükselişler 0).

### 7.2 Genel risk seviyeleri (kişisel eşik yokken)
Kaynaklarda kesin eşik yok; muhafazakâr başlangıç (değiştirilebilir sabitler):
- **High:** 12 saatte ≥ 6 hPa veya 24 saatte ≥ 8 hPa
- **Moderate:** 12 saatte ≥ 3 hPa veya 6 saatte ≥ 2.5 hPa
- **Low:** diğer
Riskli pencere: seviye ≥ Moderate olan ardışık saatler, aralarında ≤ 2 saat boşluk varsa birleştirilir.

### 7.3 Kişisel eşik
- Her ağrı kaydı için, kayıt anındaki `drop_12`, `drop_24` (geçmiş basınç: önbellek, yoksa WeatherKit geçmiş saatlik veri).
- Taban çizgisi: aynı dönemdeki ağrısız saatlerin `drop_12` dağılımı.
- **En az 5 kayıt** ve en az 14 günlük basınç verisi olunca hesaplanır. Aday eşikler 1.0–10.0 hPa, 0.5 adım; her biri için duyarlılık (ağrıların yüzde kaçı eşiği geçen düşüşten sonra) ve yanlış alarm oranı (ağrısız saatlerin yüzde kaçı eşiği geçiyor) → **Youden J = duyarlılık − yanlış alarm** en büyük olan seçilir.
- J < 0.15 ise "basınçla belirgin ilişki bulunamadı" denir ve genel eşikler kullanılır (dürüstlük: herkes basınca duyarlı değil).
- Kişisel eşik varsa risk: `drop_12 ≥ eşik` → High, `≥ 0.6 × eşik` → Moderate.
- Testler: sentetik seriler (bilinen düşüşler + yapay ağrılar) ile eşik geri bulunmalı; yetersiz veri, eşik bulunamaz ve uç değerler.

### 7.4 Bildirim planlama
- Her yenilemede: bekleyen tüm Isobar bildirimleri silinir, sonraki 48 saatin riskli pencereleri için yeniden planlanır.
- Bildirim zamanı = pencere başlangıcı − öne alma süresi (varsayılan 3 sa). Sessiz saatlere denk gelirse sessiz saat bitimine kaydırılır; pencere o zamana kadar bittiyse atlanır.
- Kurallar: pencere başına 1, günde en fazla 2 bildirim; aynı pencere bir önceki yenilemede bildirildiyse tekrar edilmez (pencere kimliği: başlangıç saati yuvarlanmış).
- Ücretsiz: yalnızca High pencereler. Pro: kişisel eşikle Moderate + High, sabah özeti (seçilen saatte "Today: calm / drop expected 2–8 PM").
- Metin örneği: "Pressure is dropping 0.20 inHg by 5 PM. Plan ahead." (tıbbi iddia yok)
- Testler: zaman/kural tablosu testleri (sessiz saat kaydırma, birleştirme, tekrar engeli, günlük üst sınır).

## 8. Mimari

```
Isobar (app)  ── SwiftUI, Observation, SwiftData
  ├─ IsobarCore (yerel Swift paketi, saf mantık + testler)
  │    PressureSeries, DropCalculator, RiskClassifier,
  │    ThresholdLearner, AlertPlanner, Units
  ├─ Services: WeatherService (WeatherKit | Mock), LocationService,
  │    SensorService (CMAltimeter), NotificationScheduler,
  │    RefreshScheduler (BGAppRefreshTask ~6 saatte bir istek, bkz. 12.1),
  │    Store (StoreKit 2: ürünler, entitlement, Transaction.updates)
  ├─ Shared (App Group): tahmin önbelleği (JSON), konum, Pro durumu,
  │    birim tercihi
  └─ IsobarWidgets (extension) ── Shared'ı okur
```
- Kalıcı veri: SwiftData `HeadacheEntry` (id, date, severity, kind, note), `PressureSample` (date, hPa, source: forecast/history/sensor). Widget SwiftData'ya erişmez; yalnızca App Group JSON önbelleği.
- Pro durumu: StoreKit 2 `Transaction.currentEntitlements` doğrulanmış sonucu; App Group'a önbellek (widget için).
- Ürün kimlikleri: `com.isobar.app.pro.monthly`, `com.isobar.app.pro.yearly`; bir abonelik grubu; ikisinde 7 günlük ücretsiz tanıtım teklifi. Yerel test için `.storekit` yapılandırma dosyası.
- Arka plan: `BGAppRefreshTaskRequest` (earliestBeginDate +6 sa), ön plana gelişte önbellek 60 dk'dan eskiyse yenileme.
- SwiftData deposu App Group kapsayıcısında (widget/intent kayıt ekleyebilsin diye, bkz. 12.6).

## 9. Tasarım yönü (benim kararım; uygulamada tasarım skill'leri ile işlenecek)
- His: hassas bir hava ölçüm aleti; sakin, güven veren, klinik değil. Şablon "ayarlar listesi" görünümünden kaçın.
- Renk: koyu lacivert/grafit zemin + tek sıcak vurgu; risk renkleri sakin (yeşil-gri / kehribar / mercan), renk hiçbir zaman tek bilgi taşıyıcısı değil (metin + ikon da var).
- Tipografi: SF Pro, sayılar tabular ve büyük; açık ve koyu tema (varsayılan sistem).
- Hareket: basınç değeri değişiminde sayı geçişi (`contentTransition(.numericText())`), grafik çizimi; Reduce Motion'a uyar.
- Erişilebilirlik: Dynamic Type, VoiceOver ("Pressure 29.84 inches, falling. Moderate risk Tuesday 2 to 8 PM"), grafik için Audio Graph / erişilebilir özet.

## 10. Kalite ve kanıt
- `IsobarCore` için önce testler (7.1–7.4), `swift test` yeşil.
- Uygulama simülatörde Mock veriyle derlenir ve çalışır; ekran görüntüleri: ilk açılış, Today (Low/Moderate/High), kayıt, geçmiş, paywall, widget'lar.
- StoreKit yapılandırma dosyasıyla deneme → satın alma → Pro açılması → widget açılması simülatörde gösterilir.
- Gerçek WeatherKit testi kullanıcının Team ID'si ve capability'si ile cihazda yapılır (bkz. 11).

## 11. Kullanıcıdan gerekecekler (kod tarafını bloklamaz)
- Apple Developer Team ID, gerçek bundle ID, WeatherKit capability + App Service etkinleştirme.
- App Store Connect'te abonelik ürünlerinin oluşturulması, Paid Apps anlaşması, Small Business Program başvurusu.
- Gizlilik politikası ve EULA için barındırma adresi (taslağı biz yazarız).

## 12. İnceleme sonrası netleştirmeler (benim kararlarım, düzeltilebilir)

1. **WeatherKit kotası (500K çağrı/ay, sunucu yok → önbellek cihaz başına):** Hedef kullanıcı başına günde ≤ 6 çağrı → ~2.500 günlük aktif kullanıcıya kadar ücretsiz.
   - Arka plan yenilemesi ~6 saatte bir (3 değil).
   - Ön plana gelişte yalnızca önbellek 60 dk'dan eskiyse çağrı.
   - **Widget kendi başına WeatherKit çağırmaz**, yalnızca App Group önbelleğini okur (6.3'teki "widget kendisi çeker" maddesi iptal).
   - Her yenileme tek istek: güncel + saatlik tahmin aynı `weather(for:including:)` çağrısında.
   - Bir çağrı sayacı App Group'ta tutulur; gün başına 12'yi aşarsa yenilemeler atlanır.
2. **Basınç örnekleri konuma bağlı:** `PressureSample` ve önbellek bir konum hücresi (~1 km'ye yuvarlanmış enlem/boylam) taşır. Konum 25 km'den fazla değişirse seri yeni bir **segment** başlatır; düşüş hesabı (7.1) segment sınırını asla aşmaz. Ağrı kaydı, kaydın anındaki konum hücresini saklar. Geriye dönük kayıtta o zamana ait örneğin konumu, yoksa mevcut konum kullanılır.
3. **Geçmiş verisi ilk gün doldurulur:** İlk konum alınınca WeatherKit'ten son 14 günün saatlik geçmişi tek çağrıyla çekilir (WeatherKit 2021'den beri geçmiş saatlik veri verir). Geriye dönük kayıtlarda eksik gün varsa tek seferlik ek çağrı. Böylece 5 geçmiş ağrısını giren kullanıcı ilk gün kişisel eşik alabilir; "14 gün veri" şartı backfill ile karşılanır.
4. **Pro, kişisel eşik yokken de ücretsizden farklıdır:** Moderate + High uyarılar (genel eşiklerle), öne alma süresi ayarı, sabah özeti, 48 sa grafik, tüm widget'lar. Eşik hazır olunca "kişisel" etiketi görünür. Paywall metni: "Learns your personal pressure threshold after about 5 logged headaches". Eşik bulunamazsa (J < 0.15) bunu açıkça söyler.
5. **Taban çizgisi (ağrısız saatler):** Seri boyunca (en fazla son 90 gün, segment içi) herhangi bir kaydın **24 saat öncesi ile 6 saat sonrası** dışında kalan saatler. Ağrı anı = kaydın saati (saate yuvarlanmış).
6. **Widget'tan kayıt (etkileşimli):** Evet. Orta widget'ta "Log headache" düğmesi (AppIntent) ve iOS 18 Kontrol Merkezi kontrolü "Log Headache" (ücretsiz). Bu yüzden **SwiftData deposu App Group kapsayıcısında** paylaşılır; widget ve intent `HeadacheEntry` ekleyebilir (yalnızca ekleme). Kilit ekranı widget'ları etkileşimsiz kalır.
7. **Risk rozetinin anlamı:** "Önümüzdeki 12 saatteki en kötü risk" + ne zaman başladığı ("Moderate · from 2 PM"). Today, widget'lar ve VoiceOver aynı tanımı kullanır (tek fonksiyon `IsobarCore.headlineRisk`). Uyarı planlama ufku tüm katmanlarda 48 sa; ücretsiz grafik 24 sa.
8. **Yalnızca iPhone (v1).** Barometre sensörü yoksa (`CMAltimeter.isRelativeAltitudeAvailable() == false`) sensör kartı gizlenir.

## 13. Builder'a bırakılanlar
- Dosya/klasör düzeni, isimlendirme, ara görünüm bileşenleri, animasyon detayları.
- Grafik ölçekleme, boş/yükleniyor/hata durumlarının görünümü (her birinin olması zorunlu).
- Önbellek dosya formatı, yenileme throttling ayrıntıları (3. bölümdeki sınırlar içinde).
- App ikonu ve görsel kimliğin ayrıntıları (9. bölüm yönünde).
