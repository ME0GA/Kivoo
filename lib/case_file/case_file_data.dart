/// ملف القضية (Case File) — the case data.
///
/// A case is one self-contained mystery: a story everybody hears, eight jobs
/// the host deals to the players, three clues the host reveals one per round,
/// and the true story revealed at the end. The player who is dealt the
/// culprit's file also gets a "means" line for every job, so they can bluff a
/// defence whichever job they are holding.
///
/// Everything here is fixed content written for Kivoo: Egyptian Arabic first,
/// with a short English line for the English UI.
library;

class CaseJob {
  /// The job as the player sees it, in Arabic and English.
  final String ar;
  final String en;

  /// How somebody with this job could have done it. Only the culprit's copy
  /// of the file is shown these lines.
  final String meansAr;
  final String meansEn;

  const CaseJob(this.ar, this.en, this.meansAr, this.meansEn);
}

class CaseClue {
  final String ar;
  final String en;

  const CaseClue(this.ar, this.en);
}

class CaseFileCase {
  final String titleAr;
  final String titleEn;
  final String victimAr;
  final String victimEn;
  final String placeAr;
  final String placeEn;
  final String storyAr;
  final String storyEn;
  final String solutionAr;
  final String solutionEn;
  final List<CaseJob> jobs;
  final List<CaseClue> clues;

  const CaseFileCase({
    required this.titleAr,
    required this.titleEn,
    required this.victimAr,
    required this.victimEn,
    required this.placeAr,
    required this.placeEn,
    required this.storyAr,
    required this.storyEn,
    required this.solutionAr,
    required this.solutionEn,
    required this.jobs,
    required this.clues,
  });
}

const List<CaseFileCase> kCaseFiles = <CaseFileCase>[
  CaseFileCase(
    titleAr: 'تورتة الفرح اللي اختفت',
    titleEn: 'The missing wedding cake',
    victimAr: 'العروسة نور',
    victimEn: 'The bride, Nour',
    placeAr: 'قاعة ليالي النيل',
    placeEn: 'Layali El-Nil hall',
    storyAr:
        'الساعة 8:40 بالليل، قبل الزفة بعشرين دقيقة، التورتة الكبيرة بتاعة '
        'العروسة نور اختفت من مطبخ القاعة. المطبخ كان فاضي، والباب الخلفي '
        'مفتوح، لكن البواب كان واقف على الباب الرئيسي ومحدش دخل من برة. '
        'يعني اللي خد التورتة واحد من الناس اللي جوّه القاعة.',
    storyEn:
        'At 8:40 PM, twenty minutes before the bride walked in, Nour\'s big '
        'wedding cake vanished from the hall kitchen. The back door was open, '
        'but the doorman was on the main gate and nobody came in from outside. '
        'So whoever took the cake was already inside.',
    solutionAr:
        'اللي خد التورتة هو خال العروسة، عم مجدي. كان واعد صحابه في فرح تاني '
        'في نفس الفندق، في قاعة الياسمين اللي تحتيهم، إنه هيجبلهم تورتة ونسي. '
        'لما شاف تورتة نور شالها على صينية ونزل بيها، وقال لعامل القاعة التانية '
        'إنها هدية من العروسة. التورتة رجعت بعد ما الخال اعترف، والزفة اتأخرت '
        'نص ساعة بس.',
    solutionEn:
        'The bride\'s uncle, Uncle Magdy, took it. He had promised friends at a '
        'second wedding downstairs that he would bring them a cake, and forgot. '
        'He carried Nour\'s cake down on a tray and told the other hall\'s staff '
        'it was a gift from the bride.',
    jobs: <CaseJob>[
      CaseJob('العروسة نور', 'The bride, Nour',
          'كنت عايزة أأخر الزفة عشان المصور لسه بيظبط الكاميرا، فخبيت التورتة في أوضتي.',
          'I wanted the walk-in delayed until the photographer was ready, so I hid it in my room.'),
      CaseJob('العريس طارق', 'The groom, Tarek',
          'أهلي لسه موصلوش، ومش عايز الزفة تبدأ من غيرهم، فشلت التورتة من المطبخ.',
          'My family had not arrived and I did not want the walk-in without them.'),
      CaseJob('خال العروسة عم مجدي', 'The bride\'s uncle, Magdy',
          'شلتها على صينية ونزلت بيها لقاعة تانية في نفس الفندق، وقلت للعامل دي هدية من العروسة.',
          'I carried it downstairs to the other hall and said it was a gift from the bride.'),
      CaseJob('شيف الحلويات سمير', 'The pastry chef, Samir',
          'أنا اللي عملت التورتة، وكانت واقفة في الشمس، شلتها للمطبخ التاني أصلحها.',
          'I made it, it was standing in the sun, so I moved it to fix the icing.'),
      CaseJob('المصور حمادة', 'The photographer, Hamada',
          'شلتها من الكادر عشان الخلفية تطلع نضيفة في الصور، ونسيت أرجّعها.',
          'I moved it out of frame for clean photos and forgot to put it back.'),
      CaseJob('منسقة الحفلة بوسي', 'The planner, Bosy',
          'خبيتها لحد ما الضيوف يقعدوا، عشان المفاجأة تطلع صح.',
          'I hid it until the guests sat down so the surprise would land.'),
      CaseJob('زميل العريس كريم', 'The groom\'s colleague, Karim',
          'أنا كنت جايب تورتة تانية هدية، وخدت تورتة العروسة بالغلط وأنا خارج.',
          'I brought a cake as a gift and took hers by mistake on my way out.'),
      CaseJob('مطرب الفرقة تامر', 'The band singer, Tamer',
          'كنت عايز أغني وأنا شايل التورتة، زي فيديو شفته، فطلعت بيها من المطبخ.',
          'I wanted to sing while carrying it, like a video I saw, so I took it out.'),
    ],
    clues: <CaseClue>[
      CaseClue(
          'كاميرا المطبخ وقفت 3 دقايق الساعة 8:40، وفي آخر لقطة باين حد لابس بدلة رمادية شايل صينية كبيرة.',
          'The kitchen camera died for three minutes at 8:40, and the last frame shows someone in a grey suit carrying a big tray.'),
      CaseClue(
          'في قاعة الياسمين اللي تحتيهم كان فيه فرح تاني، والضيوف هناك أكلوا تورتة عليها نفس وردة السكر.',
          'In the hall downstairs another wedding was running, and those guests ate a cake with the same sugar rose.'),
      CaseClue(
          'على تليفون الاستقبال رسالة صوتية: «أنا جاي بالتورتة الساعة 8 والنص، متقلقوش»، والرقم مش مسجل باسم حد من القاعة.',
          'A voice note on the reception phone: "I am coming with the cake at 8:30, don\'t worry." The number belongs to nobody in the hall.'),
    ],
  ),
  CaseFileCase(
    titleAr: 'فلوس الكوافير',
    titleEn: 'The salon money',
    victimAr: 'مدام سعاد صاحبة الكوافير',
    victimEn: 'Madame Soaad, the salon owner',
    placeAr: 'كوافير سوبر ستار، فيصل',
    placeEn: 'Super Star salon, Faisal',
    storyAr:
        'يوم الخميس، الساعة 9 وربع، علبة الإكراميات اللي فيها 12 ألف جنيه '
        'اختفت من درج الكاشير في كوافير سوبر ستار. الباب مش اتكسر، والدرج مش '
        'اتفتح بعافية، والكاميرا وقفت في نفس الدقيقة. الكوافير كان مليان '
        'زباين، ومحدش خرج من غير ما حد يشوفه.',
    storyEn:
        'On Thursday at 9:15 PM the tips box with 12,000 pounds vanished from '
        'the cash drawer at Super Star salon. No forced door, no forced drawer, '
        'and the camera stopped at the same minute. The salon was full and '
        'nobody left unseen.',
    solutionAr:
        'اللي خد الفلوس هو الكاشير محمود. كان اشترى 40 شامبو بالجملة بـ 12 ألف '
        'جنيه عشان يبيعهم على حسابه، وصاحب محل الجملة كان جاي يستلم في نفس '
        'الليلة. خد الفلوس من الدرج، ونسي الإيصال في درج المكتب. الفلوس رجعت '
        'لما مدام سعاد شافت الإيصال.',
    solutionEn:
        'The cashier, Mahmoud, took it. He had bought 40 shampoos wholesale for '
        '12,000 pounds to resell on his own, the wholesaler was collecting that '
        'night, and he left the receipt in the office drawer.',
    jobs: <CaseJob>[
      CaseJob('مدام سعاد', 'Madame Soaad',
          'أنا اللي لميت الفلوس عشان أحطها في الخزنة، ونسيت أقول لحد.',
          'I gathered the money to move it to the safe and told nobody.'),
      CaseJob('هالة الكوافيرة', 'Hala, the stylist',
          'خدت الفلوس عشان أشتري مستلزمات للمحل، وأنا اللي بدفع أصلاً.',
          'I took it to buy salon supplies, which I pay for anyway.'),
      CaseJob('دينا الكوافيرة', 'Dina, the stylist',
          'كنت محتاجة سلفة، وخدت جزء بس، مش كله.',
          'I needed an advance and took part of it, not all.'),
      CaseJob('شيماء الميكب أرتست', 'Shaimaa, the makeup artist',
          'العلبة كانت على الكرسي بتاعي، شلتها وحطيتها في الدرج عشان محدش ياخدها.',
          'The box was on my chair, so I put it in the drawer for safety.'),
      CaseJob('عم صابر الفراش', 'Saber, the cleaner',
          'أنا لقيت العلبة في سلة الزبالة وأنا بلم، ومش عارف مين حطها.',
          'I found the empty box in the bin while cleaning.'),
      CaseJob('الكاشير محمود', 'Mahmoud, the cashier',
          'أنا اللي بقفل الدرج آخر اليوم، وخدت الفلوس عشان أدفع تمن بضاعة، والإيصال في الدرج.',
          'I lock the drawer every night, I took the money for a stock payment, and the receipt is in the drawer.'),
      CaseJob('أم ياسمين الزبونة', 'Om Yasmine, the regular',
          'كنت محتاجة أكمل تمن الصبغة، وخدت من العلبة وأنا هحاسب قبل ما أمشي.',
          'I was short for my dye and took from the box to pay before leaving.'),
      CaseJob('أسطى رجب الكهربائي', 'Ragab, the electrician',
          'كنت بصلح النور وفتحت الدرج أدور على مفك.',
          'I was fixing the lights and opened the drawer looking for a screwdriver.'),
    ],
    clues: <CaseClue>[
      CaseClue(
          'كاميرا المحل وقفت 10 دقايق الساعة 9 وربع، والكابل بتاعها كان مشدود من الفيش.',
          'The salon camera went dark for ten minutes at 9:15, its cable pulled from the socket.'),
      CaseClue(
          'في سلة الزبالة برة المحل لقوا علبة الإكراميات فاضية، وعليها بصمة مكياج.',
          'The empty tips box was in the bin outside, with a makeup print on it.'),
      CaseClue(
          'في درج المكتب لقوا إيصال شراء 40 شامبو بالجملة بـ 12 ألف جنيه، مكتوب عليه اسم واحد من اللي في المحل.',
          'In the office drawer: a receipt for 40 wholesale shampoos at 12,000 pounds, in the name of one person in the salon.'),
    ],
  ),
  CaseFileCase(
    titleAr: 'ورقة الامتحان اللي طلعت',
    titleEn: 'The leaked exam',
    victimAr: 'دكتور المادة د. شوقي',
    victimEn: 'The professor, Dr Shawky',
    placeAr: 'كلية الهندسة، قاعة الكنترول',
    placeEn: 'The engineering faculty, exams office',
    storyAr:
        'قبل امتحان الاستاتيكا بيوم، ورقة الامتحان طلعت في جروب واتساب الطلبة '
        'الساعة 11 بالليل. الصورة واضحة، والورقة مطبوعة من طابعة مكتب الدكتور '
        'نفسه. الدكتور قفل المكتب بالليل، والورقة كانت في الدرج، ومحدش دخل '
        'المكتب غير اللي في الكلية.',
    storyEn:
        'A day before the statics exam the paper appeared in the students\' '
        'WhatsApp group at 11 PM. The photo was clear and the paper came off the '
        'professor\'s own printer. The office was locked and nobody from outside '
        'the faculty was in.',
    solutionAr:
        'اللي سرّب الورقة هو المعيد حسام. طبع 40 نسخة زيادة في مكتب الدكتور، '
        'وباع نسخة لصاحب مكتبة التصوير بـ 300 جنيه عشان يجمع إيجار الشقة، '
        'وصاحب المكتبة صوّرها وحطها في الجروب. الورقة اتغيرت كلها في نفس الليلة.',
    solutionEn:
        'The teaching assistant, Hossam, leaked it. He printed 40 extra copies '
        'in the professor\'s office and sold one to the copy-shop owner for 300 '
        'pounds to make rent. The shop owner photographed it and posted it.',
    jobs: <CaseJob>[
      CaseJob('د. شوقي', 'Dr Shawky',
          'أنا اللي طبعتها وحطيت نسخة في شنطتي عشان أراجعها في البيت ونسيتها.',
          'I printed it and left a copy in my bag to review at home.'),
      CaseJob('م. حسام المعيد', 'Hossam, the teaching assistant',
          'طبعتها في مكتب الدكتور، وبعت نسخة للمكتبة عشان أجمّع إيجار الشقة.',
          'I printed it in the office and sold a copy to the copy shop to make rent.'),
      CaseJob('أ. نبيلة الكنترول', 'Nabila, exams office head',
          'شلت الورقة من المكتب عشان أحفظها في خزنة الكنترول.',
          'I took the paper to lock it in the exams-office safe.'),
      CaseJob('زياد الطالب الشاطر', 'Ziad, the top student',
          'لقيت الورقة على الطابعة وصورتها بموبايلي.',
          'I found it on the printer and photographed it.'),
      CaseJob('بودي الطالب الغايب', 'Boudy, the absentee',
          'أنا محتاج أنجح، ودفعت لصاحب المكتبة يجيبها.',
          'I needed to pass and paid the copy shop to get it.'),
      CaseJob('عم رجب الفراش', 'Ragab, the janitor',
          'لقيت ورق في الزبالة ومش عارف هو إيه، سيبت مكانه.',
          'I found paper in the bin, did not know what it was, and left it.'),
      CaseJob('أمين السيكيوريتي', 'Amin, the security guard',
          'سبت المكتب مفتوح وأنا بنضف، ومشفتش حد خد حاجة.',
          'I left the office open while cleaning and saw nobody take anything.'),
      CaseJob('عصام مكتبة التصوير', 'Essam, the copy shop',
          'أنا اللي صورت الورقة وحطيتها في الجروب، حد باعهالي.',
          'I photographed the paper and posted it. Somebody sold it to me.'),
    ],
    clues: <CaseClue>[
      CaseClue(
          'الصورة اللي في الجروب اتصورت من ورق مطبوع من طابعة الدكتور، وكشف الطابعة بيقول إنها طبعته 40 نسخة الساعة 10 و50 بالليل.',
          'The photo came from paper printed on the professor\'s printer, and the printer log shows 40 copies at 10:50 PM.'),
      CaseClue(
          'في الكلية الساعة 10 و50 مكنش فيه غير السيكيوريتي والمعيد، والدكتور كان مشغول في مؤتمر برة المدينة.',
          'At 10:50 only the guard and the teaching assistant were in the building; the professor was at a conference out of town.'),
      CaseClue(
          'في مكتبة التصوير لقوا صورة سيلفي الساعة 10:55 لواحد واقف جنب الطابعة، وفي إيده ظرف بني.',
          'At the copy shop, a 10:55 selfie of someone standing by the printer holding a brown envelope.'),
    ],
  ),
];
