# Kimi K3.1 Pro · Windows ve CUDA

[Windows paketleri](https://github.com/yagzzz/kimi-k31-windows-cuda/releases) · [Kaynak kod](https://github.com/yagzzz/kimi-k31-windows-cuda) · [Güvenlik](SECURITY.md)

Windows x64 sürümü AVX2 ve FMA destekli işlemcilerde metin sohbeti için tasarlandı. Ryzen 9 7900X, 32 GB RAM ve RTX 3060 12 GB ile test edildi. Model ağırlıkları pakete dahil değil. **Tam modelle sohbet ve hız ölçümü henüz yapılmadı.** Menüdeki testler için internet veya model indirmesi gerekmez.

## Bu sürümde ne değişti?

[Ana proje](https://github.com/FareedKhan-dev/kimi-k3-in-c/tree/b26ee8231bfa4390545ef2aec3576fd834b92ba7) Kimi K3 için C motorunu, Windows desteğini ve düşük RAM ile diskten okuma altyapısını sağlıyor. [lemoncrow-lab sürümü](https://github.com/lemoncrow-lab/local-llm-kimi3/tree/e3b3d59d9cc5b782d98728d56bd07b4e7fae84ee) Linux ve 24 GB RTX 4090 için ortak ağırlıkları ilk geçişte yeniden paketliyor.

Bu sürümde K3.1 Pro için seyrek dikkat desteği ekledik. Motor özgün MXFP4/BF16 dosyalarını SSD’den doğrudan okuyor. Seçilen katmanlar RAM ve ekran kartı belleğinde kalıyor. Uzman katmanlarını işlemci çalıştırıyor.

- **İndirmeden önce** menüde **1** ile sentetik modelde işlemci ve ekran kartının aynı sonucu verdiğini kontrol edebilirsin.
- **İndirme sırasında** kesilen dosyaları aynı klasörde sürdürebilirsin. Başlatıcı dosyaların SHA-256 değerlerini kontrol eder.
- **İndirdikten sonra** menüde **6** ile aynı girdiyi CPU ve CUDA ile deneyebilirsin. Program hız oranını göstermeden önce üretilen token kimliklerini ve ilk adım skorlarının özetini karşılaştırır.

Ana projenin 8,24 GB bellek ölçümü Kimi K3’e ait. Bu sürümün tam modelle ne kadar bellek kullanacağını ve kaç token üreteceğini henüz ölçmedik.

## İlk çalıştırma

1. Windows x64 ZIP paketini yazma iznin olan bir klasöre çıkar. `Start.cmd` dosyasını çift tıklayıp **1** seç. CUDA destekli sistemde dört, sadece işlemci kullanıldığında üç mod karşılaştırılır. Son satırda `PASS` beklenir. Kaynak kodu indirdiysen ve MinGW-w64 GCC kuruluysa başlatıcı eksik motoru ilk çalıştırmada derler.
2. [OBLITERATUS/Kimi-K3.1-Pro-OBLITERATED](https://huggingface.co/OBLITERATUS/Kimi-K3.1-Pro-OBLITERATED/tree/0cd69a6683b54efb224f75cc78f88d40a760f36e) için tek bir yerel NTFS SSD biriminde en az **1,6 TB boş alan** ayır. Boş bir 2 TB NVMe uygundur. Bu sürüm özgün MXFP4/BF16 safetensors dosyalarını kullanır. GGUF dosyalarını okuyamaz.
3. İndirmeye hazır olduğunda menüde **2** seç ve modele özel bir klasör gir. Klasör adı örneği `E:\Kimi31`. Tüm dosyalar 1.561.355.761.215 bayt tutar. İndirme büyük miktarda ağ trafiği oluşturur. Boş yer yetersizse başlamaz. Kesilirse aynı klasörü seçerek sürdür. İndirme sonrası SHA-256 ve tensör düzeni kontrol edilir.
4. Dosyaları önceden edindiysen **3** ile klasörü doğrula. Bu işlem tüm dosyaları okur. Sonraki açılışlarda değişmeyen dosyalar için önceki doğrulama kaydı kullanılır. Farklı bir sürümü aynı klasöre koyma. Doğrulanan yol `model-path.txt` dosyasına yazılır.
5. **6** ile CPU ve CUDA destekli üretimi karşılaştır veya **5** ile tek bir deneme yap. **4** sohbeti açar. Her işlemden sonra menüyü yeniden açabilirsin. Konsolun başlık çubuğu destekliyorsa işlenen katmanı gösterir.

## PowerShell

Menü ve komutlar İngilizcedir. Önceki Türkçe komutlar da çalışır.

| Menü | PowerShell | İşlev |
| --- | --- | --- |
| | `-Action Status` | RAM, disk ve dosya durumunu gösterir. Varsayılan işlemdir. |
| | `-Action Menu` | Etkileşimli menüyü açar. |
| 1 | `-Action Test` | Küçük sentetik modeli çevrimdışı sınar. |
| 2 | `-Action Download` | İndirmeyi başlatır veya sürdürür. |
| 3 | `-Action Verify` | Dosya özetlerini ve tensör düzenini denetler. |
| 4 | `-Action Chat` | Sohbeti açar. |
| 5 | `-Action Benchmark` | Üç token üretip süreleri kaydeder. |
| 6 | `-Action Compare` | CPU ve CUDA sonuçlarını karşılaştırır. |
| 0 | | Çıkar. |

Komutlar `Kimi` klasöründen çalıştırılır. İçerideki `bin\kimi.exe` dosyasını tek başına açmak yerine başlatıcıyı kullan. Betik, bellek ve dosya seçeneklerini ayarlar.

```powershell
.\Kimi.ps1 -Action Status
.\Kimi.ps1 -Action Test
.\Kimi.ps1 -Action Test -Cpu
.\Kimi.ps1 -Action Download -Model E:\Kimi31
.\Kimi.ps1 -Action Verify -Model E:\Kimi31
.\Kimi.ps1 -Action Benchmark
.\Kimi.ps1 -Action Benchmark -Cpu
.\Kimi.ps1 -Action Compare
.\Kimi.ps1 -Action Chat -Thinking none -Token 128
.\Kimi.ps1 -Action Chat -NewChat -Thinking high -Token 768
```

- Başlatıcı fiziksel çekirdek sayısına göre en fazla 12 iş parçacığı seçer. Elle değiştirmek için örneğin `-Threads 8` ekle. Varsayılan düşünme seviyesi `high`, üretim sınırı 768 tokendır. Düşünme seviyeleri `none`, `low`, `high` ve `max`. Token sınırı 1–4096 arasındadır. Düşünme metni de bu sınırı tüketir. Kısa ilk denemede `none` kullan.
- `/exit` çıkar. `/reset` konuşmayı temizler. `-NewChat` önceki konuşmayı arşivler. Sorular, tamamlanmış yanıtlar ve varsa düşünme metni model klasöründe `sohbet.jsonl` içinde düz metin olarak saklanır. Yarım kalan yanıtta son soru korunur. Yeniden açınca yanıt baştan üretilir.
- `-Cpu` CUDA'yı devre dışı bırakır. GPU başlatılamadığında motor CPU üzerinde devam edebilir. Başlatıcı hangi işlemcinin kullanıldığını ölçümün sonunda belirtir.
- Bellek yetersizse diğer uygulamaları kapat, token sınırını düşür veya `-NewChat` kullan. Uzun konuşmaların önbelleği her token için yaklaşık 2,38 MB RAM kullanır. Model kartındaki azami bağlam bu bilgisayarın pratik sınırını göstermez.
- SHA-256 hatasında ilgili dosyayı klasör dışına taşı ve **2** ile yeniden dene. Dosyada değişiklik olduğundan şüpheleniyorsan **3** ile tüm dosyaların içeriğini yeniden doğrula. Model klasöründe aynı anda tek başlatıcı çalışır.

## RTX 3060 hız kazandırıyor mu?

**6** aynı kısa girdiyi önce CPU ile ardından CUDA desteğiyle çalıştırır. Başlatıcı, aynı katman sayısı RAM'de tutulmuşsa, GPU işlemleri ve önbellek kullanımı kaydedilmişse, ilk adımın 163.840 skoru ve üç token birebir eşleşmişse hız oranını gösterir. Her iki çalışmada da 93 katmanın tamamlanması ve hiç uzman atlanmaması gerekir.

Örneğin **1,20x** CUDA desteğiyle saniyede %20 daha fazla token üretildiği anlamına gelir. **0,80x** CPU'nun bu denemede daha hızlı olduğunu gösterir. Oran ilk adımdan sonraki iki token üzerinden hesaplanır. Bu kısa deneme disk önbelleğinden ve arka plan yükünden etkilenebilir. Özellikle sonuç 1'e yakınsa ölçümü tekrarla.

Model klasöründeki `kimi-benchmark-cpu.json` CPU denemesini, `kimi-benchmark.json` CUDA istenen denemeyi kaydeder. `first_step_seconds` girişin işlenmesiyle ilk üretim adımını kapsar. Programın açılışı ve model yükleme süresi hariçtir. `decode_seconds_per_token` sonraki tokenların ortalamasıdır. `cuda_gemv` GPU matris-vektör işlem sayısını, `cuda_restores` GPU önbelleğinden getirilen katman sayısını gösterir.

## Konuşma belleği

64 bit Windows sürümü sohbet boyunca her dikkat katmanının adresini sabit tutar. Windows yalnızca gereken satırlar için bellek ayırır. Yeni soru geldiğinde eski önbelleği ikinci bir alana kopyalamaz. `/reset` sonrasında bir sonraki kısa soru için kapasite küçülür. Görev Yöneticisi benzeri araçlarda ayrılan sanal adres aralığı, gerçek bellek kullanımından çok daha büyük görünebilir.

Menü testi 24 katmanda önbelleğin büyümesini, korunmasını ve serbest bırakılmasını sınar. Daha büyük deneme için `.\bin\test_k31.exe --kv-stress` çalıştırılabilir. 768 konum için 1.826 MB, 128 ek konum için 304 MB daha ayrıldı. Bu sayılar yalnızca dikkat önbelleğine aittir.

## Hız ve doğrulama sınırları

Motor 93 katmanın ortak ağırlıklarını doğrudan 96 parçalı dosya kümesinden okur. Ayrı bir 109 GB kopya oluşturmaz. CUDA, boş VRAM'den 1,5 GiB ayırarak en çok 9 GiB katman önbelleği kullanır. Buradaki BF16 matris işlemleri GPU'da yapılır. MXFP4 uzman hesapları CPU'da kalır. Sistemdeki boş RAM ve gerçek konuşma uzunluğu, bellekte tutulabilecek katmanları belirler.

Tek üretim adımında önbellek öncesi yaklaşık 109 GB ortak katman ağırlığı ve 25,8 GB seçilmiş uzman verisi kullanılır. Yaklaşık 115 GB disk okuması gerektiren bir adımda 5 GB/sn sürekli okuma bile tek başına 23 saniye tutar. Bu yalnızca örnek bir hesap. Gerçek hız için **5** ile ölçüm gerekir. SSD erişimi baskın olabileceğinden GPU hızlanması garanti edilmez.

Windows üzerinde 46 CTest kontrolü geçti. K3 referans örneğinde 32/32 konum ve 20/20 üretim tokenı eşleşti. 93 katmanlı küçük rastgele testte CUDA dahil dört mod aynı ilk adım logitlerini ve üç tokenı verdi. Gerçek dosya başlıkları ve yayımlanan boyutlarla yapılan ayrı kontrol 497.340 tensörü ve 82.432 yönlendirilen uzmanı taradı. Gerçek bir katmanın dikkat bölümündeki 21.504 değer CPU ve CUDA yollarında bit düzeyinde eşleşti. Bu son iki kontrol kısmi verilerle yapıldı. Testler tam modelin yanıt kalitesini, reddetme davranışını veya hızını doğrulamaz.

### Geliştirici için çok turlu sohbet testi

`-Tests` ile derledikten sonra Python 3 ile `py tests\check_windows_chat.py E:\Kimi31` çalıştırılabilir. Belirtilen klasörde yalnızca `tiktoken.model` ve `tokenizer_config.json` gereklidir. Test geçici dizinde sentetik 93 katmanlı modeli ve gerçek tokenleştiriciyi kullanır. Ayrı bir test programı, her adımda hesaplanan tüm skorları kaydettikten sonra geçerli bir XTML yanıtı seçer. Bu sayede ikinci soru ve `/reset` sonrasındaki üçüncü soru aynı koşullarda denenir. Başarı ölçütü üç modun 3.932.160 skorunun birebir eşleşmesidir. Normal `kimi.exe` kendi örnekleyicisini kullanır.

## Kaynaklar ve derleme

[Temel C motoru](https://github.com/FareedKhan-dev/kimi-k3-in-c/tree/b26ee8231bfa4390545ef2aec3576fd834b92ba7) Apache 2.0 lisanslıdır. Modelin kendi lisans koşulları geçerlidir. Yerel değişiklikler K3.1 DSA desteğini, doğrudan dosya okumayı, CUDA'yı, Windows konsolunu ve doğrulama araçlarını kapsar. Orijinal README'deki ölçümler farklı bir modele ve sisteme aittir.

Hazır sürüm için Python, WSL veya CUDA Toolkit kurulumu gerekmez. Yeniden derleme için 64 bit MinGW-w64 GCC 16.2 UCRT POSIX ile `.\Build.ps1 -Gcc C:\mingw64\bin\gcc.exe -Tests` kullanılabilir. Ana program ve menü testleri varsayılan derlemeye dahildir. Yalnızca kendi bilgisayarın için derliyorsan `-Native` seçeneği mevcut işlemciye göre optimizasyon yapar. CUDA çekirdeği sm_86 hedefler. `src/core/k31.cu` değiştiğinde önce `.\tools\compile-ptx.ps1 -Nvrtc C:\cuda\bin` ile CUDA 12.9 NVRTC üzerinden gömülü PTX verisini yenile.
