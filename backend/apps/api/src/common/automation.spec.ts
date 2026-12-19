import {test} from 'node:test';
import assert from 'node:assert/strict';
import {reviewText,setting,modeAction} from './automation';

const item={title:'iPhone 15 Pro',category:'Электроника',subcategory:'Телефоны',description:'В отличном состоянии, в комплекте кабель'};
test('automatic publication requires explicit opt-in',async()=>{
 const db={auditLog:{findFirst:async()=>null}};
 assert.equal((await setting(db as never,modeAction)).mode,'off');
});
test('text rules distinguish products from restricted offers',()=>{
 assert.equal(reviewText(item),null);
 assert.equal(reviewText({...item,description:'Телефон поддерживает две SIM и карту памяти'}),null);
 for(const description of ['наркотики','алкоголь','в.о.д.к.а','пистолет','банковская карта','продам сим-карту','лекарства','таблетки','вейп','сигареты','предоплата','https://example.com','кокаин','а л к о г о л ь']){
   assert.ok(reviewText({...item,description:item.description+' '+description}),description);
 }
 assert.ok(reviewText({...item,video:{}}));
 assert.equal(reviewText({...item,category:'Другое'}),null);
});

import {AdminService} from '../modules/admin/admin.service';
test('disabled, observation and automatic modes never reject, publish once only in auto',async()=>{
 for(const mode of ['off','observe','auto']){
  for(const restricted of [true,false]){
   let updates=0,logs=0,alerts=0,notifications=0,selected=0;
   const db:any={
    $transaction:(fn:any)=>fn(db),
    $executeRaw:async()=>0,
    $queryRaw:async()=>++selected>2?[]:[{id:'one',readyAt:new Date(0)}],
    auditLog:{
      findFirst:async()=>({createdAt:new Date(),metadata:{mode}}),
      create:async()=>{logs++},
    },
    userBlock:{findFirst:async()=>null},
    listing:{
      findUniqueOrThrow:async()=>({...item,description:item.description+(restricted?' водка':''),id:'one',ownerId:'owner',owner:{status:'ACTIVE'},moderationRevisions:[],photos:[{}],city:'Москва',price:1000,phone:'79111111111'}),
      findFirst:async()=>null,
      update:async({where,data}:any)=>{
       assert.equal(where.status,'PENDING');
       assert.equal(data.status,'APPROVED');
       updates++;
      },
    },
   };
   const service=new AdminService(db,{} as never,{createSystemNotification:async()=>{notifications++}} as never,{} as never,{} as never,{} as never,{notifyApprovedListing:async()=>{alerts++}} as never,{} as never);
   await (service as any).reviewNewListings();
   assert.equal(selected,mode==='off'?0:1);
   const allowed=mode==='auto'&&!restricted?1:0;
   assert.deepEqual([updates,logs,alerts,notifications],[allowed,mode==='off'?0:1,allowed,allowed]);
  }
 }
});

test('new names across categories are eligible while restrictions still take precedence',()=>{
 const examples = [
  ['Недвижимость','Земельные участки','Земельный участок 5 сот.'],
  ['Недвижимость','Дома','Дом'],
  ['Недвижимость','Квартиры','Квартира'],
  ['Авто','Легковые автомобили','Zeekr 001'],
  ['Авто','Спецтехника','Автобетоносмеситель миксер'],
  ['Спорт и отдых','Тренажёры','Штанга и скамя'],
  ['Спорт и отдых','Спортивная защита','Шлем Эндуро'],
  ['Запчасти','Кузовные детали','Замок капота Камри 80'],
  ['Электроника','Сетевое оборудование','Роутер ZONCH'],
  ['Бытовая техника','Стиральные машины','LG Direct Drive'],
  ['Для дома и дачи','Инструменты','Инструменты от FengBao'],
  ['Услуги','Ремонт','Новый вид услуги'],
  ['Животные','Овцы','Овцы'],
  ['Другое','Другое','Незнакомое название'],
 ];
 for(const [category,subcategory,title] of examples) {
   const candidate={...item,category,subcategory,title};
   assert.equal(reviewText(candidate),null,title);
   assert.ok(reviewText({...candidate,description:'Смотри описание https://example.com'}),title);
   assert.ok(reviewText({...candidate,title:title+' и водка'}),title);
   assert.ok(reviewText({...candidate,video:{}}),title);
 }
});
test('restricted offers still go to manual review across fields',()=>{
 for(const patch of [{title:'...'}, {address:'Куплю сим карту'}, {oemPartNumber:'продам вейп'},
   {car:{model:'таблетки'}},{subcategory:'Оружие'},{title:'v.a.p.e'},{title:'Патроны'},
   {title:'Продам банковскую карту'},{title:'Кокаин'},{title:'Айкос'}]){
   assert.ok(reviewText({...item,...patch}),JSON.stringify(patch));
 }
});

test('short passenger car listings still need matching attributes',()=>{
 const car={brand:'LADA (ВАЗ)',model:'2111',year:2002};
 const ad={category:'Авто',subcategory:'Легковые автомобили',title:'LADA (ВАЗ) 2111 I',description:'На ходу',car,photos:[{},{}]};
 assert.equal(reviewText(ad),null);
 assert.equal(reviewText({...ad,car:{...car,year:'2002'}}),null);
 for(const patch of [{photos:[]},{video:{}},{description:'...'}, {description:'ааааааа'}, {description:'водка'}, {car:null},{car:{...car,brand:'BMW'}},{car:{...car,model:'211'}},{car:{...car,year:0}},{subcategory:'Грузовики'}]){
   assert.ok(reviewText({...ad,...patch}),JSON.stringify(patch));
 }

});

test('short ordinary listings and property paperwork do not require manual review',()=>{
 const house={category:'Недвижимость',subcategory:'Дома',title:'Дом',description:'Дом у моря'};
 assert.equal(reviewText(house),null);
 for(const description of ['Продаю дом. Документы готовы, без долгов.', 'Имеется полный пакет документов. Рядом парк.']){
   assert.equal(reviewText({...house,description}),null);
   assert.ok(reviewText({...house,description:description+' Продам документы'}));
   assert.ok(reviewText({...house,description:description+' Нужна предоплата'}));
 }
 for(const description of ['...', 'аааа', 'Продам документы на дом', 'Телефон 8 999 222 33 44, нужна предоплата']){
   assert.ok(reviewText({...house,description}));
 }
});

test('a single restricted word anywhere in a listing prevents automatic approval',()=>{
 const clean='Уютный дом рядом с парком. '.repeat(150);
 const house={category:'Недвижимость',subcategory:'Дома',title:'Дом',description:clean};
 assert.equal(reviewText({...house,locationJson:{latitude:43.31837642168,longitude:45.69612345678}}),null);
 for(const word of ['наркотики','АЛКОГОЛЬ','сигареты','вейпы','вайпы','вайбы','вэйп','в.е.й.п','а л к о г о л ь','сиг\u200bареты']){
   for(const description of [word+' '+clean,clean+word+' '+clean,clean+'\n'+word,'Без '+word]){
     assert.ok(reviewText({...house,description}),word);
   }
   for(const patch of [{delivery:{details:[{text:word}]}},{locationJson:{label:word}},{car:{notes:word}},
      {city:word},{address:word},{title:word},{category:word},{subcategory:word},{dealType:word},
      {realEstateType:word},{clothesType:word},{clothesSize:word},{oemPartNumber:word}]){
     assert.ok(reviewText({...house,...patch}),JSON.stringify(patch));
   }
 }
});

test('phone numbers and social network names are allowed but links and restricted offers still require review',()=>{
 const description='В комплекте два джойстика, номер 8-999-222-33-44ватсап';
 for(const contact of ['WhatsApp','Instagram','Telegram','Ватсап','Вотсап','Телеграм','Инстаграм','+7 (999) 222-33-44','89992223344']){
   assert.equal(reviewText({...item,description:description+' '+contact}),null,contact);
 }
 for(const link of ['https://example.com','t.me/user','wa.me/79992223344','instagram.com/user','telegram.me/user','vk.cc/abc','example.ru','сайт.рф','tg://resolve','@user']){
   assert.match(reviewText({...item,description:description+' '+link})!,/Ссылка/,link);
 }
 for(const risk of ['предоплата','задаток','перевод на карту','продам номер','продам SIM-карту','алкоголь']){
   assert.ok(reviewText({...item,description:description+' '+risk}),risk);
 }
});

test('review waits only the remaining time and leaves a fresh submission untouched',async()=>{
 let selected=0;
 const db:any={
   $transaction:(fn:any)=>fn(db),
   $executeRaw:async()=>0,
   $queryRaw:async()=>{selected++;return [{id:'fresh',readyAt:new Date(Date.now()-2000)}]},
   auditLog:{findFirst:async()=>({createdAt:new Date(0),metadata:{mode:'auto'}})},
 };
 const delay=await (new AdminService(db) as any).reviewNewListings();
 assert.equal(selected,1);
 assert.ok(delay>2800 && delay<=3000);
});

test('pending edits keep their publication date and resolve only on approval', async () => {
  for (const mode of ['auto', 'observe']) {
    for (const restricted of [false, true]) {
      const publishedAt = new Date(1234);
      const calls: string[] = [];
      const db: any = {
        $transaction: (run: any) => run(db),
        $executeRaw: async () => 0,
        $queryRaw: async () => [{id: 'one', readyAt: new Date(0)}],
        auditLog: {
          findFirst: async () => ({createdAt: new Date(0), metadata: {mode}}),
          create: async ({data}: any) => {
            assert.equal(data.metadata.revisionId, 'edit');
            assert.equal(data.metadata.approved, !restricted && mode === 'auto');
            if (restricted) assert.match(data.metadata.reason, /Алкоголь/);
            calls.push('audit');
          },
        },
        listing: {
          findUniqueOrThrow: async () => ({
            ...item, id: 'one', ownerId: 'owner', publishedAt,
            description: item.description + (restricted ? ' (вейп)' : ''),
            owner: {status: 'ACTIVE'}, city: 'Москва', phone: '79990000000',
            price: 800n, photos: [{id: 'replacement'}],
            moderationRevisions: [{id: 'edit', snapshot: {price: '1000'}}],
          }),
          findFirst: async () => null,
          update: async ({data}: any) => {
            assert.equal(data.publishedAt, publishedAt);
            assert.equal(data.previousPrice, 1000n);
            calls.push('approve');
          },
        },
        userBlock: {findFirst: async () => null},
        listingModerationRevision: {
          updateMany: async ({where}: any) => {
            assert.deepEqual(where, {listingId: 'one', resolvedAt: null});
            calls.push('resolve');
          },
        },
      };
      const service = new AdminService(db, {} as never, {
        createSystemNotification: async () => calls.push('notify'),
      } as never, {} as never, {} as never, {} as never, undefined, {} as never);
      await (service as any).reviewNewListings();
      assert.deepEqual(calls, !restricted && mode === 'auto'
        ? ['approve', 'resolve', 'audit', 'notify'] : ['audit']);
    }
  }
});
