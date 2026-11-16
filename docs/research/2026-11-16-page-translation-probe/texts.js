// Test texts for the page translation probe, written for it (no outside
// source). About 500 words each, in paragraphs like a news article's.
self.PROBE_TEXTS = {
  en: [
    "The old lighthouse on the northern cape was switched off in the spring, after almost a hundred and forty years of service.",
    "For most of that time a keeper lived in the small stone house at its foot. He climbed the tower twice a night to wind the clockwork that turned the lens, and he wrote the weather in a thick book that is now kept in the town library.",
    "The last keeper left in 1987, when the light was made automatic. Since then a technician from the coast guard has visited once a month to change the bulbs and check the batteries.",
    "Ships no longer need the light. Every vessel that passes the cape carries satellite navigation, and the harbour authority says that no captain has asked about the lighthouse in more than ten years.",
    "The town council has not decided what to do with the building. Some members want to sell it to a hotel company, which has offered to restore the tower and turn the keeper's house into six small rooms.",
    "Others want to keep it public. A group of residents has collected more than three thousand signatures for a plan to open a small museum, with the keeper's weather books, the old lens and photographs of the ships that were wrecked on the rocks before the light was built.",
    "The museum would need about two hundred thousand euros a year to run. The group hopes that a ticket price of eight euros and a café on the ground floor would cover half of that, and that the region would pay the rest.",
    "The regional government has said only that it will look at the plan in the autumn, together with requests from four other towns.",
    "Repairs cannot wait that long. The iron gallery around the top of the tower is rusting, and an engineer's report from last year warned that parts of it could fall in a strong storm. The council has closed the path to the cape until the gallery is made safe.",
    "Walkers have ignored the fence. On a sunny weekend in June, the coast guard counted more than two hundred people on the rocks below the tower, many of them with small children.",
    "The mayor said on Tuesday that the council would pay for the repairs from its own budget, whatever it decides about the future of the building. Work on the gallery should start in September and take about ten weeks.",
    "Until then, the light will stay dark. The lens, which was made in France in 1884 and weighs almost two tonnes, will be cleaned and covered so that it is not damaged by the work.",
    "The keeper's grandson, who still lives in the town, said he did not mind which plan was chosen, as long as people could still walk up to the tower and look at the sea. His grandfather, he said, had always believed that the lighthouse belonged to everyone who needed it.",
    "The council will hold a public meeting about the two plans next month. Residents can also send their views by letter or through the town's website until the end of October.",
  ],
  tr: [
    "Kuzey burnundaki eski deniz feneri, yaklaşık yüz kırk yıllık hizmetin ardından ilkbaharda kapatıldı.",
    "Bu sürenin büyük bölümünde fenerin dibindeki küçük taş evde bir bekçi yaşadı. Bekçi, merceği döndüren saat mekanizmasını kurmak için geceleri iki kez kuleye çıkar, havanın durumunu da bugün kasaba kütüphanesinde saklanan kalın bir deftere yazardı.",
    "Son bekçi, fener otomatik hâle getirildiğinde, 1987 yılında ayrıldı. O zamandan beri sahil güvenlikten bir teknisyen ayda bir gelip ampulleri değiştiriyor ve aküleri kontrol ediyor.",
    "Gemilerin artık bu ışığa ihtiyacı yok. Burnun önünden geçen her gemide uydu navigasyonu var ve liman idaresi, on yılı aşkın süredir hiçbir kaptanın fener hakkında soru sormadığını söylüyor.",
    "Belediye meclisi binayla ne yapılacağına henüz karar vermedi. Bazı üyeler binayı, kuleyi onarmayı ve bekçi evini altı küçük odaya dönüştürmeyi teklif eden bir otel şirketine satmak istiyor.",
    "Diğerleri ise binanın halka açık kalmasını istiyor. Bir grup kasabalı, bekçinin hava defterlerini, eski merceği ve fener yapılmadan önce kayalıklarda batan gemilerin fotoğraflarını sergileyecek küçük bir müze planı için üç binden fazla imza topladı.",
    "Müzenin işletilmesi için yılda yaklaşık iki yüz bin avro gerekecek. Grup, sekiz avroluk bilet fiyatının ve zemin kattaki bir kafenin bunun yarısını karşılayacağını, kalanını da bölgenin ödeyeceğini umuyor.",
    "Bölge yönetimi yalnızca planı sonbaharda, dört başka kasabanın talepleriyle birlikte inceleyeceğini söyledi.",
    "Onarımlar o kadar bekleyemez. Kulenin tepesindeki demir balkon paslanıyor ve geçen yıl hazırlanan bir mühendis raporu, şiddetli bir fırtınada balkonun bazı parçalarının düşebileceği uyarısında bulundu. Meclis, balkon güvenli hâle getirilene kadar buruna giden patikayı kapattı.",
    "Yürüyüşçüler çite aldırmadı. Haziranda güneşli bir hafta sonu, sahil güvenlik kulenin altındaki kayalıklarda çoğu küçük çocuklu iki yüzden fazla kişi saydı.",
    "Belediye başkanı salı günü yaptığı açıklamada, binanın geleceği hakkında ne karar verilirse verilsin onarımların belediyenin kendi bütçesinden ödeneceğini söyledi. Balkondaki çalışmaların eylülde başlaması ve yaklaşık on hafta sürmesi bekleniyor.",
    "O zamana kadar fener karanlık kalacak. 1884 yılında Fransa'da yapılan ve neredeyse iki ton ağırlığındaki mercek, çalışmalar sırasında zarar görmemesi için temizlenip örtülecek.",
    "Hâlâ kasabada yaşayan bekçinin torunu, insanlar kuleye yürüyüp denize bakabildiği sürece hangi planın seçildiğini önemsemediğini söyledi. Dedesinin, fenerin ona ihtiyaç duyan herkese ait olduğuna her zaman inandığını anlattı.",
    "Meclis, iki plan hakkında gelecek ay halka açık bir toplantı yapacak. Kasabalılar görüşlerini ekim sonuna kadar mektupla ya da belediyenin internet sitesi üzerinden de iletebilecek.",
  ],
};
// One paragraph with inline markup, to see whether tags survive.
self.PROBE_HTML = {
  en: 'The <a href="#museum">museum plan</a> needs <b>about two hundred thousand euros</b> a year, says the <i>residents\' group</i>.',
  tr: '<a href="#muze">Müze planı</a> için yılda <b>yaklaşık iki yüz bin avro</b> gerektiğini <i>kasabalıların grubu</i> söylüyor.',
};
