import {test} from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {PrismaService} from '../prisma/prisma.service';
import {AdSettingsController} from './ad-settings.controller';
import {AdMetrics,report} from './ad-metrics';
import {settings,publicSettings} from './ad-settings';

test('safe defaults, strict unit IDs and no OAuth fields',()=>{
  const base=publicSettings({},false);
  assert.equal(base.external,false);
  assert.equal(base.house,true);
  assert.equal(base.search,false);
  assert.equal(base.interval,5);
  for(const payload of [{interval:4},{interval:51},{ios:{top:'demo-banner-yandex'}},
      {oauth:'private'},{rollout:101},{slides:['off']},{android:{home:'invalid'}}]){
    assert.equal(settings.safeParse(payload).success,false);
  }
  for(const os of ['ios','android']){
    const result=publicSettings({external:true,yandex:true,[os]:{enabled:true}},false);
    assert.equal(result.ios.enabled,os==='ios');
    assert.equal(result.android.enabled,os==='android');
  }
  const prod={test:false,rollout:100,external:true,yandex:true};
  assert.equal(publicSettings(prod,true).external,false);
  assert.equal(publicSettings({...prod,reviewedAt:new Date().toISOString()},false).external,false);
});

test('reject incomplete reports and handle expired token without publishing errors',async t=>{
  assert.equal(report.safeParse({data:{is_last_page:false,points:[]}}).success,false);
  const old={...process.env};
  try{
    process.env.YANDEX_ADS_OAUTH='test';
    process.env.YANDEX_ADS_PAGE_ID='1';
    t.mock.method(globalThis,'fetch',async()=>({status:401,ok:false}));
    const api=new AdMetrics({} as any,{setNxWithTtl:async()=>'OK',setWithTtl:async()=>{}} as any,{} as any);
    assert.deepEqual(await api.sync(),{status:'Проверьте токен и права'});
  }finally{process.env=old;}
});

const url=process.env.ADS_TEST_DATABASE;
test('isolated PostgreSQL: config CAS, old counters, idempotent batches and daily report',
 {skip:!url},async t=>{
  assert.match(url!,/^postgresql:\/\/\w+@localhost:55271\/postgres\?host=\/private\/tmp\/atta-ads\.[a-zA-Z0-9]+$/);
  const db=new PrismaService({datasources:{db:{url}}});
  t.after(()=>db.$disconnect());
  const redis={get:async()=>null,del:async()=>{},setWithTtl:async()=>{}} as any;
  const admin=new AdSettingsController(db,redis);
  const current=await admin.admin();
  const user={userId:randomUUID(),sessionId:randomUUID(),role:'admin' as const};
  const input={version:current.version,config:{rotate:true}};
  await admin.save(user,input);
  await assert.rejects(admin.save(user,input));
  const banner=await db.feedAd.create({data:{title:'Test',imageUrl:'https://example.org/a.jpg',durationDays:1,isActive:true}});
  assert.equal((await admin.read()).config.rotate,true);
  const metrics=new AdMetrics(db,redis,{consumeOrThrow:async()=>{}} as any);
  const body={platform:'ios',items:['shows','clicks','starts','completions'].map(kind=>({kind,id:randomUUID(),unit:banner.id}))};
  for(let i=0;i<2;i++)await metrics.record({ip:'127.0.0.1'},body);
  const found=await db.feedAd.findUniqueOrThrow({where:{id:banner.id}});
  assert.equal(found.clickCount,1n);
  assert.equal(found.impressionCount,1n);
  const rows=(await metrics.read()).rows as any[];
  assert.deepEqual(rows.find(r=>r.unit===banner.id).metrics,{shows:1,clicks:1,starts:1,completions:1});
});
