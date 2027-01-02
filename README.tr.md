# BG3 Access

[English version](README.md) · [Русская версия](README.ru.md)

BG3 Access, Baldur's Gate 3’ü görme engelli oyuncular için oynanabilir hale getirir. Ekran okuyucunla menüleri, karakter yaratma ekranlarını, diyalogları, çevreni, dövüşleri, envanteri, ticareti, günlüğü ve oyunun diğer bölümlerini seslendirir. Klavyeyle veya kontrolcüyle oynayabilirsin.

**[En yeni sürümü indir](https://github.com/glos-access/BG3Access/releases/latest)**. `BG3Access-Setup.exe` kurulumun tamamını gerçekleştirir.

[Tüm tuşlar](docs/keys.tr.md) · [English](docs/keys.md) · [Polski](docs/keys.pl.md) · [Français](docs/keys.fr.md) · [한국어](docs/keys.ko.md) · [Sorun bildir](#sorun-bildirme) · [Teşekkürler](#teşekkürler)

Mod henüz deneme aşamasında. Oyunun büyük bölümü çalışıyor ama henüz her yer oynanmadı. En çok ilk perde denendi. Lütfen çalışmayan yerleri bize bildir.

## Modun özellikleri

- **Menüler ve ekranlar.** Ana menü, tuş atamaları dahil ayarlar, Escape menüsü, kaydetme ve yükleme, günlük, hızlı seyahat dahil harita, envanter ve ekipman, Karakter Kâğıdı, büyü kitabı, ganimet, Arakla, ticaret, kamp ve dinlenme, ödüller, seviye atlama ve karakteri yeniden yapılandırma, öğreticiler ve bildirimler okunur. İlk açılıştaki lisans ve gama sayfaları ile çok oyunculu ekranlar da buna dahildir. Oyun listesi, lobi, oyunculara karakter atama, oturum ayarları, Çapraz-Oyun arkadaşları, Larian hesabı oluşturma ve oyuncu bildirme ekranlarında da ok tuşlarını, Tab ve Enter’ı kullanabilirsin.
- **Karakter Yaratımı.** Zorluk seçiminden son onaya kadar koruyucu dahil tüm aşamaları kapsar. Mod henüz yapmadığın seçimleri söyler.
- **Araç ipuçları.** Boşluk ile hemen her şeyin araç ipucunu satır satır okuyabileceğin bir sayfa olarak açabilirsin. Avantaj, büyü veya durum gibi terimlerin kendi açıklamalarına da ulaşabilirsin.
- **Diyalog ve zar atışları.** Oyun gösterdikçe konuşmalar ve yanıtlar yetenek, ırk ve sınıf etiketleriyle okunur. Zar ekranında etkenler ve bonuslar da seslendirilir.
- **Dünyayı keşfetme.** Keşif imleci partini hareket ettirmeden çevreye bakmanı sağlar. Tarayıcı karakterinin gördüklerini en yakından başlayarak yön ve mesafeleriyle listeler. Karakterler, kapılar, kaplar, eşyalar, çıkışlar, tuzaklar ve tehlikeler, ilgi noktaları ve keşfedilmemiş yerler bu listeye girer. Stereo sesler imlecin çevresindeki duvarları, eğimleri ve nesneleri bildirir.
- **Yürüme.** Parti, merdivenler dahil oyunun kendi rotalarını izleyerek imlece veya tarayıcıdaki bir nesneye yürür. Hasar, tuzak veya deneme nedeniyle durursan sebebini duyarsın.
- **Sürprizleri bozmadan görev takibi.** Tarayıcıdaki görev hedefleri, oyunun haritada işaretlediği yerleri listeler. Dört düzeyli görev yardımcısı sana daha fazla yol gösterebilir. Yalnızca gördüklerinin adını verir, ileride olacakları söylemez.
- **Dövüş.** Turlar, dövüş günlüğü, durumun ve tur sırası okunur. Dövüşte veya dışında U çevrendekileri gruplar halinde ve konumlarıyla özetler. Shift+U aynı bilgiyi satır satır listeler. Erişilebilir araç çubuğunda her aksiyonun bedelini, menzilini ve kullanılamıyorsa sebebini öğrenebilirsin. Hedef seçerken her hedefin isabet ihtimalini ve alacağı hasarı duyarsın. Hareket etmeden önce bedeli okunur.
- **Kontrolcü.** Mod tüm ekranlarda, dünyada ve dövüşte oyunun kendi kontrolcü arayüzünü izler. Tarayıcı ve bilgi alma komutları için düğme birleşimleri ekler.
- **Diller.** Mod oyunda seçtiğin dili kullanır. Bu kaynak sürüm İngilizce, Rusça, Almanca, Lehçe, Fransızca, Korece ve Türkçeyi destekler. İndirme bağlantısı ana projenin en son yayımladığı pakete gider. Bu paket henüz tüm kaynak değişikliklerini içermeyebilir. Oyunun kendi adları ve metinleri oyunda göründükleri gibi kalır.
- **Ekran okuyucular.** Konuşma Prism kütüphanesi üzerinden NVDA, JAWS, ZDSR ve diğer ekran okuyuculara iletilir.

## Gereksinimler

- 64 bit Windows 10 veya 11.
- Steam veya GOG üzerinden alınmış güncel Baldur's Gate 3. Mod DirectX 11 ile denendi. Vulkan henüz denenmedi.
- Bir ekran okuyucu. Mod en çok NVDA ile oynanıyor.
- Oyuncu profilinin oluşması için kurulumdan önce oyunu bir kez başlat.

## Kurulum

1. Baldur's Gate 3’ü kapat.
2. [En yeni sürümden](https://github.com/glos-access/BG3Access/releases/latest) `BG3Access-Setup.exe` dosyasını indirip çalıştır. Yönetici izni ister. Windows diline göre Rusça veya İngilizce konuşur.
3. Kurulum programının sorularını yanıtla. Oyunu kendisi bulur ve modun en yeni sürümünü indirir.
4. Oyunu her zamanki gibi Steam, GOG veya kurulum programının oluşturduğu kısayoldan başlat. Mod ilk ekrandan itibaren konuşur.

Kurulum programı şu değişiklikleri yapar.

- Konuşma desteği yerleşik olan Script Extender derlememizi ve yükleyicisini oyunun `bin` klasörüne yerleştirir. Script Extender çalışma günlüğünü etkinleştirir.
- Daha önce kendin ayarlamadıysan `bg3.exe` ve `bg3_dx11.exe` için Windows kilitlenme dökümlerini açar. Dosyalar `%LOCALAPPDATA%\CrashDumps` klasöründe kalır. Sen göndermedikçe hiçbir yere iletilmez.
- Kilitlenme sonrası modları yeniden etkinleştirir. Oyun kilitlenirse geride bıraktığı `ModCrashSanityCheck` klasörü kaldırılana kadar bütün modları haber vermeden devre dışı bırakır. Kurulum programı bu klasörü kaldırır. Sonraki kilitlenmelerde oyun ana menüye ulaştığında Script Extender da klasörü kaldırır. Bu durumda mod bir açılış boyunca sessiz kalır, sonraki açılışta tekrar konuşur.
- Seçenekler içindeki Oyun bölümünden Kenar kaydırma ayarını kapatır. Klavye ve fare kullanırken fare işaretçisini bir kenarda bırakırsan oyun kamerayı o yöne kaydırır. Köşede kalan işaretçi kamerayı karakterinden uzaklaştırır. Modu kaldırdığında bu ayar önceden açıksa yeniden açılır.
- Modu kurar ve oyunun mod listesinde etkinleştirir.
- Önce sana sorarak modun kullandığı harflere atanmış oyun komutlarını Ctrl ile aynı tuşun birleşimine taşır. Örneğin dünyada harita Ctrl+M olur. Bir oyun ekranında harfler arama yaptığı için J, H ve P o ekranlarda Ctrl+J, Ctrl+H ve Ctrl+P olur. Dünyada tek başlarına da çalışırlar. [Ctrl ile kullanılan oyun tuşlarına](docs/keys.tr.md#ctrl-ile-kullanılan-oyun-tuşları) bak.
- Henüz kabul edilmemişse Larian’ın mod koşulları için önce sana sorar ve iki belgenin bağlantısını verir. Onaylarsan koşulları kabul eder. Bunlar kabul edilmeden oyun hiçbir modu yüklemez.
- Steam sürümünde Larian başlatıcısı okunamadığı için sana sorarak oyunun başlatma seçeneklerine `--skip-launcher` ekler. Diğer sürümlerde başlatıcıyı atlayan “Baldur's Gate 3 (BG3 Access)” adlı bir masaüstü kısayolu oluşturmayı teklif eder.

## Güncelleme ve kaldırma

Oyun kapalıyken `BG3Access-Setup.exe` dosyasını tekrar çalıştır. Mod kuruluysa güncelleme, kaldırma veya hata bildirimi için günlükleri toplama seçeneklerini sunar. Daha yeni bir kurulum programı varsa önce kendisini güncellemek için izin ister, ardından yeni sürümle devam eder. Kurulum programı yaptığı her değişikliği aşağıda belirtilen klasördeki `install.txt` dosyasına kaydeder. Modu kaldırırken kendi yaptığı değişiklikleri geri alır. Başka modlar da gerektirdiği için kabul ettiğin mod koşulları geçerliliğini korur.

## İlk adımlar

- Ana menüde okları, Tab ve Enter’ı kullan. Boşluk araç ipuçlarını açar. Escape geri döner.
- Dünyada Page Down ve Page Up ile çevrendekileri tara. Enter veya I seçili nesneye yürür ve onu kullanır. Delete yalnızca yürür. Backspace nesnenin menüsünü açar. Z nerede olduğunu söyler. İmleci hareket ettirirsen aynı komutlar imlecin altındaki hedefe uygulanır.
- Ctrl+Shift+M mod ayarlarını açar. Oyunun Seçenekler ekranındaki BG3Access sekmesi de aynı yere gider. Burada gezinme ayarları, dünya tuşları ve modun ses sözlüğü bulunur. Ctrl+Shift+A dünya tuşlarını oyuna verir veya geri alır.
- Dövüşte Tab araç çubuğunu açar. R durumunu söyler. Boşluk turunu bitirir.
- Ctrl+Shift+F11 modun tamamını kapatır veya yeniden açar. Bu seçim o bilgisayarda saklanır. Çok oyunculu oyunda herkes modu kurmak zorunda olduğu için gören oyuncular bu tuşu kullanabilir.

Kontrolcü dahil eksiksiz liste için [Tüm tuşlar](docs/keys.tr.md) belgesine bak.

## Çok oyunculu oyun

Her oyuncunun bilgisayarında BG3Access ve beraberinde gelen Script Extender derlemesinin aynı sürümleri olmalıdır. Oyun herkeste aynı modları ister. Oyunun kendi mod denetimi BG3Access’i indiremediği için herkes katılmadan önce modun kurulum programını çalıştırmalıdır.

- Gören oyuncu Ctrl+Shift+F11 ile modu kapatabilir. Aynı tuşlara tekrar basana kadar o bilgisayarda mod her başlangıçta kapalı kalır. Kapalıyken kurulum programının Ctrl ile çalışacak şekilde değiştirdiği oyun komutları yeniden tek tuşla çalışır.
- Oyun listesi, lobi (oyuncular, hazır olma, davet, oyundan çıkarma ve oturum ayarları), oyunculara karakter atama, oturum ayarları, Çapraz-Oyun arkadaşları, Larian hesabı oluşturma ve oyuncu bildirme ekranları okunur.
- Tuşların yalnızca kendi karakterlerini yönetir. Dövüşte diğer oyuncuların karakterlerinin adları okunur. Bir turda yalnızca onların karakterleri varsa sıranın onlarda olduğu söylenir.
- Başka bir oyuncu konuşma başlattığında kimin konuştuğunu duyarsın. Ctrl+Shift+L ile konuşmaya kulak verebilirsin. Yanıtlar yalnızca seçim sana aitken okunur.
- Modun hatırladığı nesneler, dönüş yolları, işaretler ve görevler oyun kaydında saklanır. Önceki bir kayda dönünce o zamanki bilgiler geri gelir. Çok oyunculu oyunda herkes oturumu kuran oyuncunun kaydını paylaşır.
- Tek bilgisayarda iki oyuncuyla bölünmüş ekran desteklenmez.

**Henüz iki bilgisayarla denenmedi.** Bu özellikler çevrimdışı ve tek oyunculu oyunda geliştirildi ve sınandı. Sorunlarla karşılaşabilirsin. Özellikle misafir oyuncunun yürüyüşü, tarayıcısı, görev yardımcısı ve kapı durumları, ortak turda kimin anons edildiği, konuşmaları dinleme, oyuncu çıkarma, hazır olma ve karakter atama okları, sürüm uyuşmazlığında oyunun söyledikleri ve büyük bir kayıttaki bilgilerin misafire ulaşmasıyla ilgili sorunları günlük paketiyle bildir.

## Bilinen sorunlar

- Oyun henüz baştan sona denenmedi. En çok ilk perde, çok daha az ölçüde ikinci ve üçüncü perdeler denendi.
- Haritanın görüntüsü, karakter panelindeki simya sayfası ve oyun içi mod yöneticisinin arama kutusu henüz okunmuyor. Harita için tarayıcıdan ve yerler listesinden yararlanabilirsin.
- Bazı sistemlerde karakter yaratırken ad yazmak çalışmayabilir.
- Kontrolcüde klavyedeki Tab ile açılan araç çubuğu sayfası yok. Büyü yuvaları, reaksiyonları açıp kapatma, kaçma ve büyüyü daha yüksek seviyede yapma klavyeyle daha kolay.
- Seçenekler menüsünün Oyun bölümündeki Kenar kaydırma (Edge Panning) klavye ve fareyle oynarken sorun yaratır. Açıksa kamera fare işaretçisinin durduğu ekran kenarına doğru kayar. Köşede kalan işaretçi görüntüyü karakterden onlarca metre uzaklaştırır. Ayak seslerini duyamazsın ve mod sürekli kameranın uzakta olduğunu söyler. Kurulum programı ayarı kapatır. Yeniden açarsan fare işaretçisini ekran ortasında tut. F1 kamerayı geri getirir.
- Oyun, Kenar kaydırma dahil bazı ayarları tek başlarına değiştirince kaydetmez. Sonraki açılışta eski değer geri gelir. Müzik düzeyi gibi başka bir ayarı da değiştirirsen oyun hepsini kaydeder.

## Sorun bildirme

[GitHub’da bir sorun kaydı aç](https://github.com/glos-access/BG3Access/issues) ve şu bilgileri paylaş.

- Ne yaptın, ne duydun veya duymayı beklerken neyi duyamadın?
- Klavye mi kontrolcü mü kullandın? Oyunun dili neydi? Steam mi GOG mu kullanıyorsun?

Ardından günlükleri ekle. `BG3Access-Setup.exe` dosyasını yeniden çalıştırıp “Collect logs for a bug report” seçeneğini seç. Kurulum programı oyunun, Script Extender’ın ve modun günlüklerini ve kilitlenme dökümlerini İndirilenler klasörüne tek bir ZIP dosyası halinde koyar ve klasörde gösterir. Paket son kilitlenmeleri, bunların sonlandırdığı oturumları ve son üç oyun oturumunu kapsar. Böylece günler sonra bile işe yarar. Kilitlenme dökümleri küçültülür. ZIP dosyası genellikle Discord üzerinden gönderilebilecek boyutta kalır. Bu dosyayı bildirime ekle. Kurulum programı kendiliğinden hiçbir şey göndermez. ZIP içinde klasör yolları ve dolayısıyla Windows kullanıcı adın bulunur. Script Extender yalnızca son kilitlenme dökümünü saklar. Mümkünse kilitlenmenin hemen ardından günlükleri topla.

Mod hiç konuşmuyorsa veya kurulum başarısız oluyorsa aynı sürümden `BG3Access-diagnostic.bat` dosyasını da indirip çalıştır. Hiçbir ayarı değiştirmez. Masaüstüne `BG3Access-diagnostic.txt` dosyasını yazar. Bu dosyayı da ekle.

Modun kendi dosyaları ve günlükleri `%LOCALAPPDATA%\Larian Studios\Baldur's Gate 3\Script Extender\A11y` klasöründedir. Kurulum günlüğü `%TEMP%\BG3Access-setup.log` dosyasıdır.

## Teşekkürler

Modu geliştirenler

- **blindadventurer** projeyi başlattı, her derlemeyi oynayıp deniyor ve sürümleri yayımlıyor.
- **Alexandr Epaneshnikov** ([alex19EP](https://github.com/alex19EP), [glos-access](https://github.com/glos-access)) konuşma desteği yerleşik Script Extender çatalını ve modun menüleri okumak için kullandığı ekran katmanını geliştirdi. Ana menü, ayarlar, karakter yaratma, diyalog, kayıtlar, günlük, envanter, ganimet ve klavyeyle dövüş üzerinde çalıştı. Dövüş ve araç ipucu tasarımı alex19EP’nin [Rogue Trader erişilebilirlik modundan](https://github.com/alex19EP/WH40KRTAccess) geliyor.
- **[JeanStiletto](https://github.com/JeanStiletto)** tüm ekranlarda, dünyada ve dövüşte kontrolcü desteğini, Almanca çeviriyi, tarayıcıdaki nesneler için oyunun kendi menüsünü, karakter yaratmadaki ad sayfası ve seçimleri geliştirdi. Oyun denemelerinin ardından çok sayıda düzeltme yaptı.
- **[mojsior](https://github.com/mojsior)** ZDSR üzerinden konuşmayı ve hangi karakteri yönettiğinin anons edilmesini sağladı.

Modun yararlandığı çalışmalar

- **Bradley Renshaw** ([bradjrenshaw](https://github.com/bradjrenshaw)), Pathfinder: Wrath of the Righteous için [Wrath Access, şimdiki adıyla Darkvision](https://github.com/bradjrenshaw/darkvision-wotr) erişilebilirlik modunun yazarıdır. Keşif imleci, tarayıcı, dünya tuş düzeni ve gezinme sesleri o moddan uyarlanmış ve zlib lisansıyla kullanılmıştır. [Lisans bildirimi](THIRD-PARTY-NOTICES.md).
- **[Ali-Bueno](https://github.com/Ali-Bueno)** [poe2-access](https://github.com/Ali-Bueno/poe2-access) ve [d2r-access](https://github.com/Ali-Bueno/d2r-access) modlarının yazarıdır. Yalnızca yol açılıp kapandığında ses veren duvar radarı bu modlardan gelir. Radarın ıslığı ve sıçrayarak aşılabilecek yerlerde duyulan nefes sesi Ali-Bueno’nun izniyle kullanılır. [Lisans bildirimi](THIRD-PARTY-NOTICES.md).
- **[ahicks92](https://github.com/ahicks92)** Grim Dawn için [grimdark](https://github.com/ahicks92/grimdark) erişilebilirlik modunun yazarıdır. Radarın yürüyüş benzetimi ve duvar denetimleri bu çalışmayı örnek alır.
- **Ethin Probst** ([ethindp](https://github.com/ethindp)) modun konuşmasını ekran okuyucuna ileten [Prism](https://github.com/ethindp/prism) kütüphanesinin yazarıdır.
- **Norbyte** kullandığımız çatalın temelini oluşturan [BG3 Script Extender](https://github.com/Norbyte/bg3se) ve [LSLib](https://github.com/Norbyte/lslib) projelerinin yazarıdır.
- **Mazzle** [MazzleLib](https://www.nexusmods.com/baldursgate3/mods/18231), [RangeFinder](https://www.nexusmods.com/baldursgate3/mods/18219) ve Whispering Eye projelerinin yazarıdır.
  - Whispering Eye kamerayı kuzeye dönük tutmaya ve kontrolcüyle o kameraya göre oynamaya örnek oldu.
  - MazzleLib araştırmaları ve değerleri, bir noktaya giden rotanın bulunup izlenmesine, rota arama sınırına ve oyunun tıklamayla izlediği rotalarda tırmanılabilen yüksekliğe temel oldu. İşaret sinyalleri ve yakındaki nesneleri bulma konusundaki çalışmalarından da yararlandık.
  - RangeFinder dövüş araştırmalarımıza yol gösterdi. Radar da RangeFinder gibi iş yükünü zamana yayar.

Modu deneyip geri bildirim veren herkese teşekkürler. Bu moda siz şekil veriyorsunuz.

Baldur's Gate 3, Larian Studios tarafından geliştirilmiştir. BG3 Access hayranlar tarafından yapılmıştır ve Larian ile bağlantısı yoktur.

## Geliştiriciler için

Derleme, proje yapısı, yerelleştirme ve oyunun modu nasıl yüklediği [geliştirme belgesinde](docs/development.md) anlatılır.

## Lisans

MIT lisansı için [LICENSE](LICENSE) dosyasına bak. Üçüncü taraf bileşenlerin kendi lisansları vardır. Prism MPL 2.0, Wrath Access sesleri ve tasarımı zlib lisansına tabidir. Bkz. [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
