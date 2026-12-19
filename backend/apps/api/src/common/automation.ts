import { Prisma } from '@prisma/client';

export const modeAction = 'listing.automation.mode';
export const reviewAction = 'listing.automation.review';
export const greetingAction = 'support.greeting';
export const defaultGreeting = 'Здравствуйте! Мы получили ваше обращение и уже передали его модераторам. Обычно ответ приходит в ближайшее время.';

export async function setting(db: Prisma.TransactionClient, action: string) {
  const row = await db.auditLog.findFirst({
    where: { entityType: 'automation', action },
    orderBy: [{ createdAt: 'desc' }, { id: 'desc' }],
  });
  const value = row?.metadata as Record<string, unknown> | undefined;
  return {
    mode: value?.mode === 'auto' || value?.mode === 'observe' ? value.mode : 'off',
    since: row?.createdAt,
    enabled: value?.enabled !== false,
    text: typeof value?.text === 'string' ? value.text : defaultGreeting,
  };
}

const restricted: [RegExp, string][] = [
  [/наркот|марихуан|каннаб|гашиш|героин|кокаин|мефед|амфетамин|закладк|спайс|психотроп|порошок|шишк|соли|соль|конопл|cocaine|weed|drug|метадон|мдма|канабис|cannabis|heroin|mdma/iu, 'Возможные запрещённые вещества'],
  [/алкогол|спирт|водк|коньяк|виски|пив[оа]|вино|самогон|шампанск|табак|вейп|вэйп|вайп|вайбы|vape|сигар|никотин|кальян|снюс|испарител|iqos|айкос|одноразк[аиу]|vodka|whisk[e]?y|alcohol|tobacco|cigarette/iu, 'Алкоголь или никотин'],
  [/оружи|пистолет|боеприпас|винтовк|ружь|травмат|патрон|взрыв|гранат|кастет|револьвер|обрез руж|карабин|дробовик|порох|автомат калашникова|ак[- ]?47(?!\d)|огнестрел|взрывчат|pistol|rifle/iu, 'Оружие или боеприпасы'],
  [/лекарств|препарат|рецепт|таблетк|ампул|антибиотик|инсулин|капсул|дозировк|аптек|виагр|оксикодон|трамадол|прегабалин|морфин/iu, 'Медицинские товары'],
  [/банковск.{0,18}карт|карт.{0,16}(банк|сбер|тинькофф)|дебетов|кредитк|обнал|дропп?ер|сим[ -]?карт|симк[аиу]|sim[ -]?card|sim[ -]?карт|e-?sim|продам.{0,12}sim|паспорт|документ|аккаунт|готовый номер|карт[аыу] сбер|продам номер|номер с балансом/iu, 'Карты, номера или документы'],
  [/предоплат|задаток|перевод на|крипт/iu, 'Условия оплаты требуют проверки'],
  [/https?:|[a-z][a-z0-9+.-]{0,30}:\/\/|www\.|@|[а-яёa-z0-9-]{1,63}\.(?:[a-z]{2,63}|рф|рус|москва|онлайн|сайт|xn--[a-z0-9-]+)(?![a-zа-яё0-9-])/iu, 'Ссылка или адрес с @'],
];

// Category and publication readiness are validated by the publication service.
// New product names do not need to be registered here.
type ReviewItem = {
  title: string;
  description: string;
  category: string;
  subcategory: string;
  city?: string;
  address?: string;
  dealType?: string | null;
  realEstateType?: string | null;
  clothesType?: string | null;
  clothesSize?: string | null;
  oemPartNumber?: string | null;
  delivery?: unknown;
  locationJson?: unknown;
  car?: unknown;
  video?: unknown;
  photos?: readonly unknown[];
};

function shortCarReview(item: ReviewItem, description: string): string | null {
  if (!item.car || typeof item.car !== 'object' || Array.isArray(item.car)) {
    return 'Короткое описание авто · не указаны марка, модель и год';
  }
  const { brand, model, year } = item.car as Record<string, unknown>;
  const tokens = (value: string) =>
    value.normalize('NFKC').toLowerCase().match(/[\p{L}\p{N}]+/gu) ?? [];
  const title = ' ' + tokens(item.title).join(' ') + ' ';
  const matches = (value: unknown) => {
    if (typeof value !== 'string') return false;
    const words = tokens(value);
    return words.length > 0 && title.includes(' ' + words.join(' ') + ' ');
  };
  if (!matches(brand) || !matches(model)) {
    return 'Короткое описание авто · проверьте марку и модель в названии и параметрах';
  }
  if ((typeof year !== 'string' && typeof year !== 'number') ||
      !/^\d{4}$/.test(String(year)) || Number(year) < 1886 ||
      Number(year) > new Date().getUTCFullYear() + 1) {
    return 'Короткое описание авто · год выпуска не указан или некорректен';
  }
  if (!item.photos?.length) return 'Нет фотографий автомобиля';
  return shortDescriptionReview(description);
}

function shortDescriptionReview(description: string): string | null {
  const letters = description.normalize('NFKC').toLowerCase().match(/\p{L}/gu) ?? [];
  if (letters.length < 4 || new Set(letters).size < 3) {
    return 'Короткое описание · недостаточно текста';
  }
  return null;
}

// Read nested text without treating coordinates and other numbers as phone numbers.
function extraText(...values: unknown[]): string {
  const parts: string[] = [];
  while (values.length) {
    const value = values.pop();
    if (typeof value === 'string') parts.push(value);
    else if (value && typeof value === 'object') {
      for (const child of Object.values(value)) values.push(child);
    }
  }
  return parts.join(' ');
}

export function reviewText(item: ReviewItem): string | null {
  // Only ignore routine property paperwork phrases in the description.
  // A separate offer to sell documents must still trigger review.
  const body = item.category === 'Недвижимость'
    ? item.description.replace(/(?:^|[.!?\n]\s*)(?:документы (?:готовы|в порядке|на руках)|(?:имеется |есть )?полный пакет документов)(?=\s*[,!.?]|\s*$)/giu, ' ')
    : item.description;
  const text = [item.title,body,item.category,item.subcategory,
    item.city,item.address,item.dealType,item.realEstateType,item.clothesType,
    item.clothesSize,item.oemPartNumber,JSON.stringify(item.car??{}),
    extraText(item.delivery, item.locationJson)]
    .join(' ').normalize('NFKC').toLowerCase().replace(/\p{Cf}/gu,'');
  const letters: Record<string,string> = {a:'а',e:'е',o:'о',p:'р',c:'с',x:'х',y:'у',k:'к',m:'м',t:'т',b:'в','0':'о'};
  const folded=text.replace(/[aeopcxykmtb0]/g, c=>letters[c]??c);
  const compact = (s: string) => s.replace(/[^а-яёa-z0-9]/gu,'');
  const variants = [text, folded, compact(text), compact(folded)];
  for (const [pattern, reason] of restricted) {
    if (variants.some(s => pattern.test(s))) return reason;
  }
  if (item.video) return 'Прикреплено видео · требуется просмотр';
  if (!/[\p{L}\p{N}]/u.test(item.title)) return 'Проверьте название объявления';
  const description = item.description.trim();
  if (description.length >= 15 && /[\p{L}\p{N}]/u.test(description)) return null;
  if (item.category === 'Авто' && item.subcategory !== 'Легковые автомобили') {
    return 'Короткое описание транспорта · требуется 15 символов';
  }
  if (item.category === 'Авто' && item.subcategory === 'Легковые автомобили') {
    return shortCarReview(item, description);
  }
  return shortDescriptionReview(description);
}
