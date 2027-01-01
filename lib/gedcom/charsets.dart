/// Les jeux de caractères des anciens fichiers GEDCOM.
///
/// Un octet inconnu n'est jamais effacé : il donne un caractère visible, que
/// l'on peut corriger. Un accent sans lettre composée reste à côté de la sienne.
library;

/// Mac OS avant OS X, à partir de l'octet 0x80.
const macRoman = 'ÄÅÇÉÑÖÜáàâäãåçéèêëíìîïñóòôöõúùûü†°¢£§•¶ß®©™´¨≠ÆØ∞±≤≥¥µ∂∑∏π∫ªºΩæø¿¡¬√ƒ≈∆«»…\u00A0ÀÃÕŒœ–—“”‘’÷◊ÿŸ⁄€‹›\uFB01\uFB02‡·‚„‰ÂÊÁËÈÍÎÏÌÓÔ\uF8FFÒÚÛÙıˆ˜¯˘˙˚¸˝˛ˇ';

/// MS-DOS en Europe de l'Ouest (page 850), à partir de l'octet 0x80.
const dosLatin = 'ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜø£Ø×ƒáíóúñÑªº¿®¬½¼¡«»░▒▓│┤ÁÂÀ©╣║╗╝¢¥┐└┴┬├─┼ãÃ╚╔╩╦╠═╬¤ðÐÊËÈıÍÎÏ┘┌█▄¦Ì▀ÓßÔÒõÕµþÞÚÛÙýÝ¯´\u00AD±‗¾¶§÷¸°¨·¹³²■\u00A0';

/// ANSEL place l'accent avant la lettre : octet, accent isolé, lettres, lettres composées.
const anselMarks = <int, (int, String, String)>{
  0xE0: (0x0309, 'AEIOUYaeiouy', 'ẢẺỈỎỦỶảẻỉỏủỷ'),
  0xE1: (0x0300, 'AEINOUWYaeinouwy', 'ÀÈÌǸÒÙẀỲàèìǹòùẁỳ'),
  0xE2: (0x0301, 'ACEGIKLMNOPRSUWYZacegiklmnoprsuwyz', 'ÁĆÉǴÍḰĹḾŃÓṔŔŚÚẂÝŹáćéǵíḱĺḿńóṕŕśúẃýź'),
  0xE3: (0x0302, 'ACEGHIJOSUWYZaceghijosuwyz', 'ÂĈÊĜĤÎĴÔŜÛŴŶẐâĉêĝĥîĵôŝûŵŷẑ'),
  0xE4: (0x0303, 'AEINOUVYaeinouvy', 'ÃẼĨÑÕŨṼỸãẽĩñõũṽỹ'),
  0xE5: (0x0304, 'AEGIOUYaegiouy', 'ĀĒḠĪŌŪȲāēḡīōūȳ'),
  0xE6: (0x0306, 'AEGIOUaegiou', 'ĂĔĞĬŎŬăĕğĭŏŭ'),
  0xE7: (0x0307, 'ABCDEFGHIMNOPRSTWXYZabcdefghmnoprstwxyz', 'ȦḂĊḊĖḞĠḢİṀṄȮṖṘṠṪẆẊẎŻȧḃċḋėḟġḣṁṅȯṗṙṡṫẇẋẏż'),
  0xE8: (0x0308, 'AEHIOUWXYaehiotuwxy', 'ÄËḦÏÖÜẄẌŸäëḧïöẗüẅẍÿ'),
  0xE9: (0x030C, 'ACDEGHIKLNORSTUZacdeghijklnorstuz', 'ǍČĎĚǦȞǏǨĽŇǑŘŠŤǓŽǎčďěǧȟǐǰǩľňǒřšťǔž'),
  0xEA: (0x030A, 'AUauwy', 'ÅŮåůẘẙ'),
  0xEB: (0xFE20, '', ''),
  0xEC: (0xFE21, '', ''),
  0xED: (0x0315, '', ''),
  0xEE: (0x030B, 'OUou', 'ŐŰőű'),
  0xEF: (0x0310, '', ''),
  0xF0: (0x0327, 'CDEGHKLNRSTcdeghklnrst', 'ÇḐȨĢḨĶĻŅŖŞŢçḑȩģḩķļņŗşţ'),
  0xF1: (0x0328, 'AEIOUaeiou', 'ĄĘĮǪŲąęįǫų'),
  0xF2: (0x0323, 'ABDEHIKLMNORSTUVWYZabdehiklmnorstuvwyz', 'ẠḄḌẸḤỊḲḶṂṆỌṚṢṬỤṾẈỴẒạḅḍẹḥịḳḷṃṇọṛṣṭụṿẉỵẓ'),
  0xF3: (0x0324, 'Uu', 'Ṳṳ'),
  0xF4: (0x0325, 'Aa', 'Ḁḁ'),
  0xF5: (0x0333, '', ''),
  0xF6: (0x0332, '', ''),
  0xF7: (0x0326, 'STst', 'ȘȚșț'),
  0xF8: (0x031C, '', ''),
  0xF9: (0x032E, 'Hh', 'Ḫḫ'),
  0xFA: (0xFE22, '', ''),
  0xFB: (0xFE23, '', ''),
  0xFE: (0x0313, '', ''),
};

const anselSingles = {
  0xA1: 'Ł', 0xA2: 'Ø', 0xA3: 'Đ', 0xA4: 'Þ', 0xA5: 'Æ', 0xA6: 'Œ', 0xA7: '\u02B9', 0xA8: '·', 0xA9: '♭', 0xAA: '®', 0xAB: '±', //
  0xAC: 'Ơ', 0xAD: 'Ư', 0xAE: '\u02BC', 0xB0: '\u02BB', 0xB1: 'ł', 0xB2: 'ø', 0xB3: 'đ', 0xB4: 'þ', 0xB5: 'æ', 0xB6: 'œ', 0xB7: '\u02BA',
  0xB8: 'ı', 0xB9: '£', 0xBA: 'ð', 0xBC: 'ơ', 0xBD: 'ư', 0xBE: '□', 0xBF: '■', 0xC0: '°', 0xC1: 'ℓ', 0xC2: '℗', 0xC3: '©', 0xC4: '♯',
  0xC5: '¿', 0xC6: '¡', 0xC7: 'ß', 0xC8: '€', 0xCD: 'e', 0xCE: 'o', 0xCF: 'ß',
};
