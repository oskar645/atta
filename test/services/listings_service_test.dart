import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:atta/src/models/listing.dart';
import 'package:atta/src/models/car_specs.dart';
import 'package:atta/src/services/api/api_client.dart';
import 'package:atta/src/services/api/api_exception.dart';
import 'package:atta/src/services/api/listings_api.dart';
import 'package:atta/src/services/api/media_api.dart';
import 'package:atta/src/services/auth/auth_models.dart';
import 'package:atta/src/services/auth/token_storage.dart';
import 'package:atta/src/services/listings_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('recent listing cache is bounded and remains fresh', () {
    final service =
        ListingsService(api: _FakeListingsApi(), mediaApi: _FakeMediaApi());
    for (var index = 0; index < 301; index++) {
      service.cacheListings(<Listing>[
        Listing.fromMap(_listingMap(const <String>[], id: 'cached-$index')),
      ]);
    }
    expect(service.peekListingById('cached-0'), isNull);
    expect(service.peekListingById('cached-300'), isNotNull);
    expect(service.isListingFresh('cached-300'), isTrue);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('publishing with 3 valid photos uploads all 3', () async {
    final mediaApi = _FakeMediaApi();
    final service = ListingsService(
      api: _FakeListingsApi(),
      mediaApi: mediaApi,
    );
    final files = await _createPhotos(3);

    final result = await service.createListing(
      ownerId: 'user-1',
      ownerEmail: 'user@example.com',
      ownerName: 'User',
      title: 'Товар',
      description: 'Описание',
      category: 'Электроника',
      subcategory: 'Телефоны',
      price: 1000,
      phone: '+79990000000',
      phoneHidden: false,
      city: 'Москва',
      delivery: const <String, bool>{'pickup': true},
      photos: files,
    );

    expect(mediaApi.uploadCalls, 3);
    expect(mediaApi.sortOrders, [0, 1, 2]);
    expect(result.photoUploadResult.uploadedCount, 3);
    expect(result.photoUploadResult.failedCount, 0);
    await _deleteFiles(files);
  });

  test('create clothes listing omits empty optional size', () async {
    final api = _FakeListingsApi();
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    await service.createListing(
      ownerId: 'user-1',
      ownerEmail: 'user@example.com',
      ownerName: 'User',
      title: 'Куртка',
      description: 'Описание',
      category: 'Одежда',
      subcategory: 'Женская одежда',
      price: 1000,
      phone: '+79990000000',
      phoneHidden: false,
      city: 'Москва',
      delivery: const <String, bool>{'pickup': true},
      photos: const <File>[],
    );

    expect(api.lastCreateBody.containsKey('clothes_size'), isFalse);
  });

  test('real-estate listing sends selected coordinates to backend', () async {
    final api = _FakeListingsApi();
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    await service.createListing(
      ownerId: 'user-1',
      ownerEmail: 'user@example.com',
      ownerName: 'User',
      title: 'Дом',
      description: 'Описание',
      category: 'Недвижимость',
      subcategory: 'Дома',
      price: 5000000,
      phone: '+79990000000',
      phoneHidden: false,
      city: 'Чеченская Республика, Гудермес',
      delivery: const <String, bool>{},
      photos: const <File>[],
      latitude: 43.3530186,
      longitude: 46.1049578,
    );

    expect(api.lastCreateBody['address'], 'Чеченская Республика, Гудермес');
    expect(api.lastCreateBody['location'], {
      'latitude': 43.3530186,
      'longitude': 46.1049578,
    });
  });

  test('legacy listing request without coordinates remains valid', () async {
    final api = _FakeListingsApi();
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    await service.createListing(
      ownerId: 'user-1',
      ownerEmail: 'user@example.com',
      ownerName: 'User',
      title: 'Дом',
      description: 'Описание',
      category: 'Недвижимость',
      subcategory: 'Дома',
      price: 5000000,
      phone: '+79990000000',
      phoneHidden: false,
      city: 'Чеченская Республика, Гудермес',
      delivery: const <String, bool>{},
      photos: const <File>[],
    );

    expect(api.lastCreateBody.containsKey('location'), isFalse);
    expect(api.lastCreateBody['address'], 'Чеченская Республика, Гудермес');
  });

  for (final size in ['XL', '46', 'One Size']) {
    test('create clothes listing sends optional size $size', () async {
      final api = _FakeListingsApi();
      final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

      await service.createListing(
        ownerId: 'user-1',
        ownerEmail: 'user@example.com',
        ownerName: 'User',
        title: 'Куртка',
        description: 'Описание',
        category: 'Одежда',
        subcategory: 'Женская одежда',
        price: 1000,
        phone: '+79990000000',
        phoneHidden: false,
        city: 'Москва',
        delivery: const <String, bool>{'pickup': true},
        photos: const <File>[],
        clothesType: 'Верхняя одежда',
        clothesSize: size,
      );

      expect(api.lastCreateBody['clothes_size'], size);
    });
  }

  test('create non-clothes listing does not send optional size', () async {
    final api = _FakeListingsApi();
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    await service.createListing(
      ownerId: 'user-1',
      ownerEmail: 'user@example.com',
      ownerName: 'User',
      title: 'Телефон',
      description: 'Описание',
      category: 'Электроника',
      subcategory: 'Телефоны',
      price: 1000,
      phone: '+79990000000',
      phoneHidden: false,
      city: 'Москва',
      delivery: const <String, bool>{'pickup': true},
      photos: const <File>[],
      clothesSize: 'XL',
    );

    expect(api.lastCreateBody.containsKey('clothes_size'), isFalse);
  });

  test('create auto parts listing sends optional OEM number', () async {
    final api = _FakeListingsApi();
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    await service.createListing(
      ownerId: 'user-1',
      ownerEmail: 'user@example.com',
      ownerName: 'User',
      title: 'Фара',
      description: 'Описание',
      category: 'Запчасти',
      subcategory: 'Оптика',
      price: 1000,
      phone: '+79990000000',
      phoneHidden: false,
      city: 'Москва',
      delivery: const <String, bool>{'pickup': true},
      photos: const <File>[],
      oemPartNumber: '81150-06C70',
    );

    expect(api.lastCreateBody['oem_part_number'], '81150-06C70');
  });

  test('create non-parts listing does not send optional OEM number', () async {
    final api = _FakeListingsApi();
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    await service.createListing(
      ownerId: 'user-1',
      ownerEmail: 'user@example.com',
      ownerName: 'User',
      title: 'Товар',
      description: 'Описание',
      category: 'Электроника',
      subcategory: 'Телефоны',
      price: 1000,
      phone: '+79990000000',
      phoneHidden: false,
      city: 'Москва',
      delivery: const <String, bool>{'pickup': true},
      photos: const <File>[],
      oemPartNumber: '81150-06C70',
    );

    expect(api.lastCreateBody.containsKey('oem_part_number'), isFalse);
  });

  test('update auto parts listing can clear optional OEM number', () async {
    final api = _FakeListingsApi();
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    await service.updateListing(
      listingId: 'listing-1',
      title: 'Фара',
      description: 'Описание',
      category: 'Запчасти',
      subcategory: 'Оптика',
      price: 1000,
      phone: '+79990000000',
      phoneHidden: false,
      city: 'Москва',
      delivery: const <String, bool>{'pickup': true},
      oemPartNumber: '',
    );

    expect(api.lastUpdateBody['oem_part_number'], '');
  });

  test('increment view sends stable guest viewer device id', () async {
    final api = _FakeListingsApi();
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    await service.incrementView('listing-1');
    await service.incrementView('listing-1');

    expect(api.incrementViewCalls, 2);
    expect(api.lastIncrementViewListingId, 'listing-1');
    expect(api.lastIncrementViewUserId, isNull);
    expect(api.incrementViewDeviceIds, hasLength(2));
    expect(api.incrementViewDeviceIds.first, isNotEmpty);
    expect(api.incrementViewDeviceIds.last, api.incrementViewDeviceIds.first);
  });

  test('increment view keeps authenticated user id and device id', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'timeweb_current_user': '''
{"uid":"user-1","email":"u@example.com","display_name":"User"}
''',
    });
    final api = _FakeListingsApi();
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    await service.incrementView('listing-1');

    expect(api.lastIncrementViewUserId, 'user-1');
    expect(api.incrementViewDeviceIds.single, isNotEmpty);
  });

  test('increment view updates the cached count from the server response',
      () async {
    final api = _FakeListingsApi()..incrementViewResultCount = 23;
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());
    service.cacheListings(<Listing>[
      Listing.fromMap(_listingMap(const <String>[], id: 'listing-1', viewCount: 20)),
    ]);

    await service.incrementView('listing-1');

    expect(service.peekListingById('listing-1')?.viewCount, 23);
  });

  test('one failed photo reports partial failure without silent drop',
      () async {
    final mediaApi = _FakeMediaApi(failIndexes: <int>{1});
    final service = ListingsService(
      api: _FakeListingsApi(),
      mediaApi: mediaApi,
    );
    final files = await _createPhotos(3);

    final result = await service.createListing(
      ownerId: 'user-1',
      ownerEmail: 'user@example.com',
      ownerName: 'User',
      title: 'Товар',
      description: 'Описание',
      category: 'Электроника',
      subcategory: 'Телефоны',
      price: 1000,
      phone: '+79990000000',
      phoneHidden: false,
      city: 'Москва',
      delivery: const <String, bool>{'pickup': true},
      photos: files,
    );

    expect(mediaApi.uploadCalls, 3);
    expect(result.photoUploadFailed, isTrue);
    expect(result.photoUploadResult.uploadedCount, 2);
    expect(result.photoUploadResult.failedCount, 1);
    expect(result.photoUploadResult.failures.single.index, 1);
    expect(
      result.photoUploadResult.failures.single.message,
      'Не удалось загрузить фото. Попробуйте ещё раз.',
    );
    await _deleteFiles(files);
  });

  test('broken heic image returns russian error instead of silent loss',
      () async {
    final mediaApi = _FakeMediaApi();
    final service = ListingsService(
      api: _FakeListingsApi(),
      mediaApi: mediaApi,
    );
    final file = File(
      '${Directory.systemTemp.path}/atta-photo-${DateTime.now().microsecondsSinceEpoch}.heic',
    );
    await file.writeAsBytes(const <int>[0, 1, 2, 3, 4]);

    final result = await service.uploadListingPhotos(
      listingId: 'listing-1',
      photos: <File>[file],
    );

    expect(result.uploadedCount, 0);
    expect(result.failedCount, 1);
    expect(
      result.failures.single.message,
      'Не удалось обработать фото. Попробуйте выбрать другое фото.',
    );
    expect(mediaApi.uploadCalls, 0);
    await file.delete();
  });

  test('upload status reports preparing then uploading then uploaded',
      () async {
    final mediaApi = _FakeMediaApi();
    final service = ListingsService(
      api: _FakeListingsApi(),
      mediaApi: mediaApi,
    );
    final files = await _createPhotos(1);
    final states = <String>[];
    final messages = <String>[];

    final result = await service.uploadListingPhotos(
      listingId: 'listing-1',
      photos: files,
      onStatusChanged: (status) {
        states.add(status.state);
        messages.add(status.message);
      },
    );

    expect(result.failedCount, 0);
    expect(states, <String>['preparing', 'uploading', 'uploaded']);
    expect(messages, <String>['Сжимаем фото...', 'Загружаем...', 'Загружено']);
    await _deleteFiles(files);
  });

  test('newest listing appears first by publishedAt and createdAt', () async {
    final service = ListingsService(
      api: _FakeListingsApi(
        listItems: <Map<String, dynamic>>[
          _listingMap(
            const <String>[],
            id: 'new',
            status: 'approved',
            publishedAt: '2026-06-19T10:00:10.000Z',
            createdAt: '2026-06-19T09:00:00.000Z',
            updatedAt: '2026-06-19T09:30:00.000Z',
          ),
          _listingMap(
            const <String>[],
            id: 'old',
            status: 'approved',
            publishedAt: '2026-06-19T10:00:05.000Z',
            createdAt: '2026-06-19T10:00:00.000Z',
            updatedAt: '2026-06-19T12:00:00.000Z',
            viewCount: 999,
          ),
          _listingMap(
            const <String>[],
            id: 'draft',
            status: 'pending',
            publishedAt: null,
            createdAt: '2026-06-19T10:00:20.000Z',
            updatedAt: '2026-06-19T13:00:00.000Z',
          ),
        ],
      ),
      mediaApi: _FakeMediaApi(),
    );

    final items = await service.getListings(
      category: 'Все',
      search: '',
    );

    expect(items.map((item) => item.id).toList(), ['new', 'old']);
  });

  test('matches feed filters by price and supported car specs', () {
    final service = ListingsService(api: _FakeListingsApi());
    final listing = Listing.fromMap(
      _listingMap(
        const <String>['https://example.com/car.jpg'],
        status: 'approved',
        category: 'Авто',
        subcategory: 'Легковые автомобили',
        price: 1200000,
        car: const CarSpecs(
          brand: 'Haval',
          model: 'Dargo X',
          generation: 'I',
          year: 2024,
          mileageKm: 18000,
          transmission: 'Робот',
          drive: 'Полный',
          fuel: 'Бензин',
          engineVolume: 2,
          owners: 1,
          isCleared: true,
        ),
      ),
    );

    expect(
      service.matchesFeedFilters(
        listing,
        const ListingFeedFilters(
          category: 'Авто',
          search: '',
          priceFrom: 1000000,
          priceTo: 1300000,
          autoBrand: 'Haval',
          autoModel: 'Dargo X',
          autoYearFrom: 2023,
          autoYearTo: 2025,
          autoMileageFrom: 10000,
          autoMileageTo: 20000,
          autoTransmission: 'Робот',
          autoDrive: 'Полный',
          autoFuel: 'Бензин',
          autoEngineVolumeFrom: 1.8,
          autoEngineVolumeTo: 2.2,
          autoOwners: 1,
          autoCleared: true,
          onlyWithPhoto: true,
        ),
      ),
      isTrue,
    );
    expect(
      service.matchesFeedFilters(
        listing,
        const ListingFeedFilters(
          category: 'Авто',
          search: '',
          autoDrive: 'Передний',
        ),
      ),
      isFalse,
    );
  });

  test('opening old listing does not move it to top locally', () async {
    final api = _FakeListingsApi(
      listItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'fresh',
          status: 'approved',
          publishedAt: '2026-06-19T10:00:10.000Z',
          createdAt: '2026-06-19T10:00:10.000Z',
          updatedAt: '2026-06-19T10:00:10.000Z',
        ),
        _listingMap(
          const <String>[],
          id: 'old',
          status: 'approved',
          publishedAt: '2026-06-19T10:00:00.000Z',
          createdAt: '2026-06-19T10:00:00.000Z',
          updatedAt: '2026-06-19T10:00:00.000Z',
        ),
      ],
      findByIdItems: <String, Map<String, dynamic>>{
        'old': _listingMap(
          const <String>[],
          id: 'old',
          status: 'approved',
          publishedAt: '2026-06-19T10:00:00.000Z',
          createdAt: '2026-06-19T10:00:00.000Z',
          updatedAt: '2026-06-19T13:00:00.000Z',
          viewCount: 500,
        ),
      },
    );
    final service = ListingsService(
      api: api,
      mediaApi: _FakeMediaApi(),
    );

    final firstLoad = await service.getListings(category: 'Все', search: '');
    final opened = await service.getListingById('old');
    final secondLoad = await service.getListings(category: 'Все', search: '');

    expect(firstLoad.map((item) => item.id).toList(), ['fresh', 'old']);
    expect(opened?.id, 'old');
    expect(secondLoad.map((item) => item.id).toList(), ['fresh', 'old']);
  });

  test(
      'public feed preserves backend paid ordering instead of resorting by time',
      () async {
    final service = ListingsService(
      api: _FakeListingsApi(
        listItems: <Map<String, dynamic>>[
          for (var i = 0; i < 8; i++)
            _listingMap(
              const <String>[],
              id: 'head-${i + 1}',
              status: 'approved',
              publishedAt:
                  '2026-06-19T10:${(59 - i).toString().padLeft(2, '0')}:00.000Z',
            ),
          _listingMap(
            const <String>[],
            id: 'vip',
            status: 'approved',
            publishedAt: '2026-06-19T01:00:00.000Z',
            promotions: <String, dynamic>{
              'activeVip': <String, dynamic>{
                'id': 'promo-vip',
                'type': 'vip',
                'title': 'VIP',
                'status': 'active',
                'startsAt': '2026-06-19T12:00:00.000Z',
                'endsAt': '2099-06-19T12:00:00.000Z',
              },
            },
          ),
          _listingMap(
            const <String>[],
            id: 'tail',
            status: 'approved',
            publishedAt: '2026-06-19T09:00:00.000Z',
          ),
        ],
      ),
      mediaApi: _FakeMediaApi(),
    );

    final items = await service.getListings(category: 'Все', search: '');

    expect(
      items.map((item) => item.id).toList(),
      [
        'head-1',
        'head-2',
        'head-3',
        'head-4',
        'head-5',
        'head-6',
        'head-7',
        'head-8',
        'vip',
        'tail'
      ],
    );
  });

  test('refreshFeedAfterPromotion clears feed cache and reloads updated order',
      () async {
    final api = _FakeListingsApi(
      listItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'fresh',
          status: 'approved',
          publishedAt: '2026-06-19T10:00:00.000Z',
        ),
        _listingMap(
          const <String>[],
          id: 'promoted',
          status: 'approved',
          publishedAt: '2026-06-19T09:00:00.000Z',
        ),
      ],
      findByIdItems: <String, Map<String, dynamic>>{
        'promoted': _listingMap(
          const <String>[],
          id: 'promoted',
          status: 'approved',
          publishedAt: '2026-06-19T09:00:00.000Z',
          promotions: <String, dynamic>{
            'activeVip': <String, dynamic>{
              'id': 'promo-vip',
              'type': 'vip',
              'title': 'VIP',
              'status': 'active',
              'startsAt': '2026-06-19T12:00:00.000Z',
              'endsAt': '2099-06-19T12:00:00.000Z',
            },
          },
        ),
      },
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    final firstLoad = await service.getListings(category: 'Все', search: '');
    expect(firstLoad.map((item) => item.id).toList(), ['fresh', 'promoted']);
    expect(api.listQueries, hasLength(1));

    api.listItems
      ..clear()
      ..addAll(<Map<String, dynamic>>[
        for (var i = 0; i < 7; i++)
          _listingMap(
            const <String>[],
            id: 'head-${i + 1}',
            status: 'approved',
            publishedAt:
                '2026-06-19T10:${(59 - i).toString().padLeft(2, '0')}:00.000Z',
          ),
        _listingMap(
          const <String>[],
          id: 'fresh',
          status: 'approved',
          publishedAt: '2026-06-19T10:00:00.000Z',
        ),
        _listingMap(
          const <String>[],
          id: 'promoted',
          status: 'approved',
          publishedAt: '2026-06-19T09:00:00.000Z',
          promotions: <String, dynamic>{
            'activeVip': <String, dynamic>{
              'id': 'promo-vip',
              'type': 'vip',
              'title': 'VIP',
              'status': 'active',
              'startsAt': '2026-06-19T12:00:00.000Z',
              'endsAt': '2099-06-19T12:00:00.000Z',
            },
          },
        ),
      ]);

    service.refreshFeedAfterPromotion(
      listing: Listing.fromMap(api.findByIdItems['promoted']!),
    );
    final secondLoad = await service.getListings(category: 'Все', search: '');

    expect(api.listQueries.length, greaterThan(1));
    expect(secondLoad.map((item) => item.id).toList().take(9), [
      'head-1',
      'head-2',
      'head-3',
      'head-4',
      'head-5',
      'head-6',
      'head-7',
      'fresh',
      'promoted',
    ]);
  });

  test('my listings use private endpoint and keep favorites count', () async {
    final storage = TokenStorage();
    await storage.saveSession(
      accessToken: 'token',
      refreshToken: 'refresh',
      currentUser: const AuthUser(uid: 'user-1'),
    );
    final api = _FakeListingsApi(
      myListItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'mine-1',
          status: 'approved',
          viewCount: 3,
          favoriteCount: 2,
        ),
      ],
    );
    final service = ListingsService(
      api: api,
      mediaApi: _FakeMediaApi(),
    );

    final items = await service.getMyListingsByStatuses(
      'user-1',
      statuses: const {'approved'},
    );

    expect(api.myListingsCalls, 1);
    expect(api.listQueries, isEmpty);
    expect(items.single.favoriteCount, 2);
  });

  test('my listings filter out foreign owner rows and deduplicate results',
      () async {
    final storage = TokenStorage();
    await storage.saveSession(
      accessToken: 'token',
      refreshToken: 'refresh',
      currentUser: const AuthUser(uid: 'user-1'),
    );
    final api = _FakeListingsApi(
      myListItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'mine-1',
          status: 'approved',
          ownerId: 'user-1',
        ),
        _listingMap(
          const <String>[],
          id: 'mine-1',
          status: 'approved',
          ownerId: 'user-1',
        ),
        _listingMap(
          const <String>[],
          id: 'foreign-1',
          status: 'approved',
          ownerId: 'user-2',
        ),
      ],
    );
    final service = ListingsService(
      api: api,
      mediaApi: _FakeMediaApi(),
    );

    final items = await service.getMyListingsByStatuses(
      'user-1',
      statuses: const {'approved'},
    );

    expect(items.map((item) => item.id).toList(), <String>['mine-1']);
  });

  test('my listings use requested uid even before cached current user restore',
      () async {
    await TokenStorage().clear();
    final api = _FakeListingsApi(
      myListItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'mine-1',
          status: 'approved',
          ownerId: 'user-1',
        ),
        _listingMap(
          const <String>[],
          id: 'foreign-1',
          status: 'approved',
          ownerId: 'user-2',
        ),
      ],
    );
    final service = ListingsService(
      api: api,
      mediaApi: _FakeMediaApi(),
    );

    final items = await service.getMyListingsByStatuses(
      'user-1',
      statuses: const {'approved'},
    );

    expect(items.map((item) => item.id).toList(), <String>['mine-1']);
    expect(api.myListingsCalls, 1);
  });

  test('my listings single-flight reuses one in-flight request', () async {
    await TokenStorage().saveSession(
      accessToken: 'token',
      refreshToken: 'refresh',
      currentUser: const AuthUser(uid: 'user-1'),
    );
    final completer = Completer<Map<String, dynamic>>();
    final api = _DelayedMyListingsApi(responseCompleter: completer);
    final service = ListingsService(
      api: api,
      mediaApi: _FakeMediaApi(),
    );

    final first = service.getMyListingsByStatuses(
      'user-1',
      statuses: const {'approved'},
    );
    final second = service.getMyListingsByStatuses(
      'user-1',
      statuses: const {'approved'},
    );

    expect(api.myListingsCalls, 1);

    completer.complete(
      <String, dynamic>{
        'items': <Map<String, dynamic>>[
          _listingMap(
            const <String>[],
            id: 'mine-1',
            status: 'approved',
            ownerId: 'user-1',
          ),
        ],
        'nextCursor': null,
        'hasMore': false,
      },
    );

    final results = await Future.wait(<Future<List<Listing>>>[first, second]);
    expect(results[0].single.id, 'mine-1');
    expect(results[1].single.id, 'mine-1');
    expect(api.myListingsCalls, 1);
  });

  test('resetSession clears previous account my listings cache', () async {
    final storage = TokenStorage();
    await storage.saveSession(
      accessToken: 'token-1',
      refreshToken: 'refresh-1',
      currentUser: const AuthUser(uid: 'user-1'),
    );
    final api = _FakeListingsApi(
      myListItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'mine-user-1',
          status: 'approved',
          ownerId: 'user-1',
        ),
      ],
    );
    final service = ListingsService(
      api: api,
      mediaApi: _FakeMediaApi(),
    );

    final firstItems = await service.getMyListingsByStatuses(
      'user-1',
      statuses: const {'approved'},
    );

    await storage.saveSession(
      accessToken: 'token-2',
      refreshToken: 'refresh-2',
      currentUser: const AuthUser(uid: 'user-2', isAdmin: true),
    );
    service.resetSession();
    api.myListItems
      ..clear()
      ..add(
        _listingMap(
          const <String>[],
          id: 'mine-user-2',
          status: 'approved',
          ownerId: 'user-2',
        ),
      );

    final secondItems = await service.getMyListingsByStatuses(
      'user-2',
      statuses: const {'approved'},
    );

    expect(firstItems.map((item) => item.id).toList(), <String>['mine-user-1']);
    expect(
        secondItems.map((item) => item.id).toList(), <String>['mine-user-2']);
    expect(api.myListingsCalls, 2);
  });

  test('my listings timeout returns cached items and allows next refresh',
      () async {
    await TokenStorage().saveSession(
      accessToken: 'token',
      refreshToken: 'refresh',
      currentUser: const AuthUser(uid: 'user-1'),
    );
    final api = _FakeListingsApi(
      myListItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'mine-1',
          status: 'approved',
          ownerId: 'user-1',
        ),
      ],
    );
    final service = ListingsService(
      api: api,
      mediaApi: _FakeMediaApi(),
    );

    final first = await service.getMyListingsByStatuses(
      'user-1',
      statuses: const {'approved'},
    );
    expect(first.single.id, 'mine-1');

    api.myListingsError = TimeoutException('Future not completed');
    final cached = await service.getMyListingsByStatuses(
      'user-1',
      statuses: const {'approved'},
      forceRefresh: true,
    );
    expect(cached.single.id, 'mine-1');
    expect(
        service.lastMyListingsErrorForUser('user-1'), isA<TimeoutException>());

    api.myListingsError = null;
    api.myListItems
      ..clear()
      ..add(
        _listingMap(
          const <String>[],
          id: 'mine-2',
          status: 'approved',
          ownerId: 'user-1',
        ),
      );
    final refreshed = await service.getMyListingsByStatuses(
      'user-1',
      statuses: const {'approved'},
      forceRefresh: true,
    );
    expect(refreshed.single.id, 'mine-2');
    expect(service.lastMyListingsErrorForUser('user-1'), isNull);
  });

  test('archive removes listing from cached public feed immediately', () async {
    final api = _FakeListingsApi(
      listItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'listing-1',
          status: 'approved',
          publishedAt: '2026-06-19T10:00:10.000Z',
        ),
      ],
      findByIdItems: <String, Map<String, dynamic>>{
        'listing-1': _listingMap(
          const <String>[],
          id: 'listing-1',
          status: 'archived',
          publishedAt: '2026-06-19T10:00:10.000Z',
        ),
      },
    );
    final service = ListingsService(
      api: api,
      mediaApi: _FakeMediaApi(),
    );

    final before = await service.getListings(category: 'Все', search: '');
    await service.archiveListing(listingId: 'listing-1', status: 'archived');
    final after = await service.getListings(category: 'Все', search: '');

    expect(before.map((item) => item.id).toList(), ['listing-1']);
    expect(after, isEmpty);
  });

  test('refreshListingsByOwner deduplicates and keeps newest approved first',
      () async {
    final api = _FakeListingsApi(
      listItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'listing-old',
          status: 'approved',
          publishedAt: '2026-06-19T10:00:00.000Z',
        ),
      ],
    );
    final service = ListingsService(
      api: api,
      mediaApi: _FakeMediaApi(),
    );

    final firstLoad = await service.getListingsByOwnerAll('user-1');
    api.listItems
      ..clear()
      ..addAll(<Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'listing-old',
          status: 'approved',
          publishedAt: '2026-06-19T10:00:00.000Z',
        ),
        _listingMap(
          const <String>[],
          id: 'listing-old',
          status: 'approved',
          publishedAt: '2026-06-19T10:00:00.000Z',
        ),
        _listingMap(
          const <String>[],
          id: 'listing-new',
          status: 'approved',
          publishedAt: '2026-06-19T11:00:00.000Z',
        ),
      ]);

    final refreshed = await service.refreshListingsByOwner('user-1');

    expect(firstLoad.map((item) => item.id).toList(), <String>['listing-old']);
    expect(
      refreshed.map((item) => item.id).toList(),
      <String>['listing-new', 'listing-old'],
    );
    expect(
      service.peekListingsByOwner('user-1').map((item) => item.id).toList(),
      <String>['listing-new', 'listing-old'],
    );
  });

  test('uploaded photo updates cached listing immediately', () async {
    final api = _FakeListingsApi(
      listItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'listing-1',
          status: 'approved',
          publishedAt: '2026-06-19T10:00:10.000Z',
        ),
      ],
      findByIdItems: <String, Map<String, dynamic>>{
        'listing-1': _listingMap(
          const <String>[],
          id: 'listing-1',
          status: 'approved',
          publishedAt: '2026-06-19T10:00:10.000Z',
        ),
      },
    );
    final service = ListingsService(
      api: api,
      mediaApi: _FakeMediaApi(),
    );
    final files = await _createPhotos(1);

    await service.getListings(category: 'Все', search: '');
    final updated = await service.uploadListingPhotos(
      listingId: 'listing-1',
      photos: files,
    );
    final cached = await service.getListings(category: 'Все', search: '');

    expect(updated.listing?.photoUrls.length, 1);
    expect(cached.single.photoUrls.length, 1);
    await _deleteFiles(files);
  });

  test('archive removes listing from active cache immediately', () async {
    await TokenStorage().saveSession(
      accessToken: 'token',
      refreshToken: 'refresh',
      currentUser: const AuthUser(uid: 'user-1'),
    );
    final api = _FakeListingsApi(
      myListItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'listing-1',
          status: 'approved',
          publishedAt: '2026-06-19T10:00:10.000Z',
        ),
      ],
    );
    final service = ListingsService(
      api: api,
      mediaApi: _FakeMediaApi(),
    );

    await service.getMyListingsByStatuses(
      'user-1',
      statuses: const {'approved'},
    );
    await service.archiveListing(
      listingId: 'listing-1',
      status: 'archived',
    );

    expect(
      service.peekMyListingsByStatuses(statuses: const {'approved'}),
      isEmpty,
    );
    expect(
      service.peekMyListingsByStatuses(statuses: const {'archived'}).single.id,
      'listing-1',
    );
  });

  test('sold moves listing into sold cache immediately', () async {
    await TokenStorage().saveSession(
      accessToken: 'token',
      refreshToken: 'refresh',
      currentUser: const AuthUser(uid: 'user-1'),
    );
    final api = _FakeListingsApi(
      myListItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'listing-1',
          status: 'approved',
          publishedAt: '2026-06-19T10:00:10.000Z',
        ),
      ],
    );
    final service = ListingsService(
      api: api,
      mediaApi: _FakeMediaApi(),
    );

    await service.getMyListingsByStatuses(
      'user-1',
      statuses: const {'approved'},
    );
    await service.archiveListing(
      listingId: 'listing-1',
      status: 'sold',
    );

    expect(
      service.peekMyListingsByStatuses(statuses: const {'approved'}),
      isEmpty,
    );
    expect(
      service.peekMyListingsByStatuses(statuses: const {'sold'}).single.id,
      'listing-1',
    );
  });

  test('paged my listings approved load is available through peek', () async {
    final api = _FakeListingsApi(
      myListItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'active-1',
          status: 'approved',
          ownerId: 'user-1',
        ),
      ],
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    final page = await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'approved'},
      limit: 20,
    );

    expect(page.items.map((item) => item.id), <String>['active-1']);
    expect(
      service.peekMyListingsByStatuses(
          statuses: const {'approved'}).map((item) => item.id),
      <String>['active-1'],
    );
  });

  test('stale empty my listings cache is not final for archived tab', () async {
    final api = _FakeListingsApi(myListItems: <Map<String, dynamic>>[]);
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    final active = await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'approved'},
    );
    expect(active.items, isEmpty);
    expect(api.myListingsCalls, 1);

    api.myListItems.add(
      _listingMap(
        const <String>[],
        id: 'archive-1',
        status: 'archived',
        ownerId: 'user-1',
      ),
    );

    final archived = await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'archived'},
    );

    expect(archived.items.map((item) => item.id), <String>['archive-1']);
    expect(api.myListingsCalls, 2);
    expect(api.myListingsQueries.last['status'], 'archived');
  });

  test('stale empty my listings cache is not final for active tab', () async {
    final api = _FakeListingsApi(myListItems: <Map<String, dynamic>>[]);
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'archived'},
    );

    api.myListItems.add(
      _listingMap(
        const <String>[],
        id: 'active-1',
        status: 'approved',
        ownerId: 'user-1',
      ),
    );

    final active = await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'approved'},
    );

    expect(active.items.map((item) => item.id), <String>['active-1']);
    expect(api.myListingsCalls, 2);
    expect(api.myListingsQueries.last['status'], 'approved');
  });

  test('confirmed empty my listings page does not duplicate fresh request',
      () async {
    final api = _FakeListingsApi(myListItems: <Map<String, dynamic>>[]);
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    final first = await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'approved'},
    );
    final second = await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'approved'},
    );

    expect(first.items, isEmpty);
    expect(second.items, isEmpty);
    expect(api.myListingsCalls, 1);
  });

  test('detail refresh event keeps loaded active my listings cache', () async {
    final api = _FakeListingsApi(
      myListItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'active-1',
          status: 'approved',
          ownerId: 'user-1',
        ),
      ],
      findByIdItems: <String, Map<String, dynamic>>{
        'active-1': _listingMap(
          const <String>[],
          id: 'active-1',
          status: 'approved',
          ownerId: 'user-1',
          viewCount: 2,
        ),
      },
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'approved'},
    );
    await service.refreshListingById('active-1');

    final cached =
        service.peekMyListingsByStatuses(statuses: const {'approved'});
    expect(cached.map((item) => item.id), <String>['active-1']);
    expect(cached.single.viewCount, 2);
  });

  test('paged my listings refresh and pagination update only requested status',
      () async {
    final api = _FakeListingsApi(
      myListItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'active-1',
          status: 'approved',
          ownerId: 'user-1',
        ),
        _listingMap(
          const <String>[],
          id: 'active-2',
          status: 'approved',
          ownerId: 'user-1',
        ),
        _listingMap(
          const <String>[],
          id: 'archive-1',
          status: 'archived',
          ownerId: 'user-1',
        ),
      ],
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    await service.getMyListingsByStatuses(
      'user-1',
      statuses: const {'archived'},
    );
    final firstPage = await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'approved'},
      limit: 1,
    );
    await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'approved'},
      limit: 1,
      cursor: firstPage.nextCursor,
    );

    expect(
      service.peekMyListingsByStatuses(
          statuses: const {'approved'}).map((item) => item.id),
      unorderedEquals(<String>['active-1', 'active-2']),
    );
    expect(
      service.peekMyListingsByStatuses(
          statuses: const {'archived'}).map((item) => item.id),
      <String>['archive-1'],
    );

    api.myListItems
      ..removeWhere((item) => item['id'] == 'active-1')
      ..add(
        _listingMap(
          const <String>[],
          id: 'active-3',
          status: 'approved',
          ownerId: 'user-1',
        ),
      );
    await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'approved'},
      limit: 20,
      forceRefresh: true,
    );

    expect(
      service.peekMyListingsByStatuses(
          statuses: const {'approved'}).map((item) => item.id),
      unorderedEquals(<String>['active-2', 'active-3']),
    );
    expect(
      service.peekMyListingsByStatuses(
          statuses: const {'archived'}).map((item) => item.id),
      <String>['archive-1'],
    );
  });

  test('composite archive page keeps archived and sold rows in cache',
      () async {
    final api = _FakeListingsApi(
      myListItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'archive-1',
          status: 'archived',
          ownerId: 'user-1',
        ),
        _listingMap(
          const <String>[],
          id: 'sold-1',
          status: 'sold',
          ownerId: 'user-1',
        ),
      ],
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    final first = await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'archived', 'sold'},
      forceRefresh: true,
    );
    final second = await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'archived', 'sold'},
      forceRefresh: true,
    );

    expect(
      first.items.map((item) => item.id),
      unorderedEquals(<String>['archive-1', 'sold-1']),
    );
    expect(
      second.items.map((item) => item.id),
      unorderedEquals(<String>['archive-1', 'sold-1']),
    );
    expect(
      service.peekMyListingsByStatuses(
          statuses: const {'archived', 'sold'}).map((item) => item.id),
      unorderedEquals(<String>['archive-1', 'sold-1']),
    );
    expect(
      api.myListingsQueries.map((query) => query['status']).toSet(),
      <String>{'archived', 'sold'},
    );
  });

  test('composite archive pagination respects limit and deduplicates pages',
      () async {
    final api = _FakeListingsApi(
      myListItems: <Map<String, dynamic>>[
        for (var index = 0; index < 3; index++)
          _listingMap(
            const <String>[],
            id: 'archive-$index',
            status: 'archived',
            ownerId: 'user-1',
          ),
        for (var index = 0; index < 3; index++)
          _listingMap(
            const <String>[],
            id: 'sold-$index',
            status: 'sold',
            ownerId: 'user-1',
          ),
      ],
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    final first = await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'archived', 'sold'},
      limit: 4,
      forceRefresh: true,
    );
    final second = await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'archived', 'sold'},
      limit: 4,
      cursor: first.nextCursor,
    );
    final allIds = <String>{
      ...first.items.map((item) => item.id),
      ...second.items.map((item) => item.id),
    };

    expect(first.items, hasLength(4));
    expect(first.hasMore, isTrue);
    expect(first.nextCursor, isNotEmpty);
    expect(second.items, hasLength(2));
    expect(second.hasMore, isFalse);
    expect(allIds, hasLength(6));
    expect(
      service
          .peekMyListingsByStatuses(statuses: const {'archived', 'sold'})
          .map((item) => item.id)
          .toSet(),
      allIds,
    );
  });

  test('stale paged response cannot overwrite a newer listing update',
      () async {
    final api = _SwitchableDelayedMyListingsApi(
      myListItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'archive-current',
          status: 'archived',
          ownerId: 'user-1',
        ),
      ],
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());
    await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'archived'},
    );

    final delayed = Completer<Map<String, dynamic>>();
    api.delayedResponse = delayed;
    final staleRequest = service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'archived'},
      forceRefresh: true,
    );
    service.applyExternalListingUpdate(
      Listing.fromMap(
        _listingMap(
          const <String>[],
          id: 'sold-new',
          status: 'sold',
          ownerId: 'user-1',
        ),
      ),
    );
    delayed.complete(<String, dynamic>{
      'items': <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'archive-stale',
          status: 'archived',
          ownerId: 'user-1',
        ),
      ],
      'hasMore': false,
      'nextCursor': null,
    });
    await staleRequest;

    expect(
      service.peekMyListingsByStatuses(
          statuses: const {'archived', 'sold'}).map((item) => item.id),
      unorderedEquals(<String>['archive-current', 'sold-new']),
    );
  });

  test('archive after paged my listings load moves listing between statuses',
      () async {
    await TokenStorage().saveSession(
      accessToken: 'token',
      refreshToken: 'refresh',
      currentUser: const AuthUser(uid: 'user-1'),
    );
    final api = _FakeListingsApi(
      myListItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'active-1',
          status: 'approved',
          ownerId: 'user-1',
        ),
      ],
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    await service.getMyListingsPageByStatuses(
      'user-1',
      statuses: const {'approved'},
    );
    await service.archiveListing(listingId: 'active-1', status: 'archived');

    expect(
      service.peekMyListingsByStatuses(statuses: const {'approved'}),
      isEmpty,
    );
    expect(
      service.peekMyListingsByStatuses(
          statuses: const {'archived'}).map((item) => item.id),
      <String>['active-1'],
    );
  });

  test('getListingsPage returns first page with cursor metadata', () async {
    final api = _FakeListingsApi(
      listItems: List<Map<String, dynamic>>.generate(
        25,
        (index) => _listingMap(
          const <String>[],
          id: 'listing-$index',
          status: 'approved',
          publishedAt:
              '2026-07-01T10:${(59 - index).toString().padLeft(2, '0')}:00.000Z',
        ),
      ),
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    final page = await service.getListingsPage(
      category: 'Все',
      search: '',
      limit: 20,
    );

    expect(page.items, hasLength(20));
    expect(page.hasMore, isTrue);
    expect((page.nextCursor ?? '').isNotEmpty, isTrue);
  });

  test('getListingsPage preserves search and category on next page', () async {
    final api = _FakeListingsApi(
      listItems: List<Map<String, dynamic>>.generate(
        30,
        (index) => _listingMap(
          const <String>[],
          id: 'listing-$index',
          status: 'approved',
          publishedAt:
              '2026-07-01T10:${(59 - index).toString().padLeft(2, '0')}:00.000Z',
        ),
      ),
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    final firstPage = await service.getListingsPage(
      category: 'Электроника',
      search: 'Товар',
      limit: 20,
    );
    final secondPage = await service.getListingsPage(
      category: 'Электроника',
      search: 'Товар',
      limit: 20,
      cursor: firstPage.nextCursor,
    );

    expect(firstPage.items, hasLength(20));
    expect(secondPage.items, hasLength(10));
    expect(api.listQueries.first['category'], 'Электроника');
    expect(api.listQueries.first['search'], 'Товар');
    expect(api.listQueries.last['category'], 'Электроника');
    expect(api.listQueries.last['search'], 'Товар');
    expect(api.listQueries.last['cursor'], firstPage.nextCursor);
  });

  test('getListingsPage trusts server search matches for smart search cases',
      () async {
    final cases = <({String id, String query, String title, String? oem})>[
      (
        id: 'oem-plain',
        query: '778899',
        title: 'Фара',
        oem: '778899',
      ),
      (
        id: 'oem-dashed',
        query: '778899',
        title: 'Фара',
        oem: '77-88-99',
      ),
      (
        id: 'oem-mixed',
        query: '8115006C70',
        title: 'Фара',
        oem: '81150-06C70',
      ),
      (
        id: 'oem-short',
        query: '1234',
        title: 'Кронштейн',
        oem: '1234',
      ),
      (
        id: 'oem-long',
        query: '123456789012345',
        title: 'Блок',
        oem: '123456789012345',
      ),
      (
        id: 'translit-toyota',
        query: 'Тойота Камри',
        title: 'Toyota Camry',
        oem: null,
      ),
      (
        id: 'alias-rayban',
        query: 'Рейбан',
        title: 'Ray-Ban',
        oem: null,
      ),
      (
        id: 'typo-samsung',
        query: 'Samsng',
        title: 'Samsung',
        oem: null,
      ),
    ];

    for (final testCase in cases) {
      final api = _FakeListingsApi(
        listItems: <Map<String, dynamic>>[
          _listingMap(
            const <String>[],
            id: testCase.id,
            title: testCase.title,
            status: 'approved',
            oemPartNumber: testCase.oem,
          ),
        ],
      );
      final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

      final page = await service.getListingsPage(
        category: 'Все',
        search: testCase.query,
        limit: 20,
      );

      expect(page.items.map((item) => item.id), <String>[testCase.id]);
      expect(api.listQueries.single['search'], testCase.query);
    }
  });

  test('getListingsPage still applies non-search filters to server results',
      () async {
    final api = _FakeListingsApi(
      listItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'matching-category',
          title: 'Toyota Camry',
          category: 'Авто',
          status: 'approved',
        ),
        _listingMap(
          const <String>[],
          id: 'wrong-category',
          title: 'Toyota Camry',
          category: 'Электроника',
          status: 'approved',
        ),
        _listingMap(
          const <String>[],
          id: 'pending',
          title: 'Toyota Camry',
          category: 'Авто',
          status: 'pending',
        ),
      ],
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    final page = await service.getListingsPage(
      category: 'Авто',
      search: 'Тойота Камри',
      limit: 20,
    );

    expect(page.items.map((item) => item.id), <String>['matching-category']);
  });

  test('getListingsPage can request VIP interleave feed mode', () async {
    final api = _FakeListingsApi(
      listItems: List<Map<String, dynamic>>.generate(
        3,
        (index) => _listingMap(
          const <String>[],
          id: 'listing-$index',
          status: 'approved',
        ),
      ),
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    await service.getListingsPage(
      category: 'Все',
      search: '',
      limit: 20,
      useVipInterleave: true,
      vipRotation: 2,
      bumpRotation: 3,
    );

    expect(api.listQueries.single['feedMode'], 'vip_interleave_v1');
    expect(api.listQueries.single['vipRotation'], 2);
    expect(api.listQueries.single['bumpRotation'], 3);
  });

  test('getPublicOwnerListingsPage requests approved owner page', () async {
    final api = _FakeListingsApi(
      listItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'listing-1',
          status: 'approved',
          ownerId: 'seller-1',
        ),
      ],
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    final page = await service.getPublicOwnerListingsPage(
      ownerId: 'seller-1',
      status: 'approved',
      limit: 20,
    );

    expect(page.items.map((item) => item.id), <String>['listing-1']);
    expect(api.listQueries.single['ownerId'], 'seller-1');
    expect(api.listQueries.single['status'], 'approved');
    expect(api.listQueries.single['limit'], 20);
    expect(api.listQueries.single.containsKey('publicMode'), isFalse);
  });

  test('getPublicOwnerListingsPage requests public archive mode and filters',
      () async {
    final api = _FakeListingsApi(
      listItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'archived-1',
          status: 'archived',
          ownerId: 'seller-1',
        ),
        _listingMap(
          const <String>[],
          id: 'sold-1',
          status: 'sold',
          ownerId: 'seller-1',
        ),
        _listingMap(
          const <String>[],
          id: 'deleted-1',
          status: 'deleted',
          ownerId: 'seller-1',
        ),
        _listingMap(
          const <String>[],
          id: 'rejected-1',
          status: 'rejected',
          ownerId: 'seller-1',
        ),
        _listingMap(
          const <String>[],
          id: 'pending-1',
          status: 'pending',
          ownerId: 'seller-1',
        ),
      ],
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    final page = await service.getPublicOwnerListingsPage(
      ownerId: 'seller-1',
      status: 'archive',
      limit: 20,
    );

    expect(page.items.map((item) => item.id).toSet(),
        <String>{'archived-1', 'sold-1'});
    expect(api.listQueries.single['ownerId'], 'seller-1');
    expect(api.listQueries.single['publicMode'], 'archive');
    expect(api.listQueries.single.containsKey('status'), isFalse);
  });

  test('getVipListingsPage calls dedicated VIP endpoint with pagination',
      () async {
    final api = _FakeListingsApi(
      listItems: List<Map<String, dynamic>>.generate(
        12,
        (index) => _listingMap(
          const <String>[],
          id: 'vip-$index',
          status: 'approved',
          promotions: const <String, dynamic>{
            'activeVip': <String, dynamic>{
              'type': 'vip',
              'title': 'VIP',
              'status': 'active',
              'endsAt': '2099-07-01T10:00:00.000Z',
              'costBonus': 150,
            },
          },
        ),
      ),
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    final page = await service.getVipListingsPage(limit: 10);
    final nextPage = await service.getVipListingsPage(
      limit: 10,
      cursor: page.nextCursor,
    );

    expect(page.items, hasLength(10));
    expect(page.items.first.hasVipPromotion, isTrue);
    expect(page.hasMore, isTrue);
    expect(nextPage.items, hasLength(2));
    expect(api.vipQueries.first['limit'], 10);
    expect(api.vipQueries.last['cursor'], page.nextCursor);
  });

  test('getVipListingsPage sends category filter without changing default call',
      () async {
    final api = _FakeListingsApi(
      listItems: List<Map<String, dynamic>>.generate(
        2,
        (index) => _listingMap(
          const <String>[],
          id: 'vip-$index',
          status: 'approved',
          promotions: const <String, dynamic>{
            'activeVip': <String, dynamic>{
              'type': 'vip',
              'title': 'VIP',
              'status': 'active',
              'endsAt': '2099-07-01T10:00:00.000Z',
              'costBonus': 150,
            },
          },
        ),
      ),
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    await service.getVipListingsPage(limit: 10);
    await service.getVipListingsPage(limit: 10, category: 'Авто');

    expect(api.vipQueries.first.containsKey('category'), isFalse);
    expect(api.vipQueries.last['category'], 'Авто');
  });

  test('getVipListingsPage sends optional search without changing empty call',
      () async {
    final api = _FakeListingsApi(
      listItems: List<Map<String, dynamic>>.generate(
        2,
        (index) => _listingMap(
          const <String>[],
          id: 'vip-$index',
          status: 'approved',
          promotions: const <String, dynamic>{
            'activeVip': <String, dynamic>{
              'type': 'vip',
              'title': 'VIP',
              'status': 'active',
              'endsAt': '2099-07-01T10:00:00.000Z',
              'costBonus': 150,
            },
          },
        ),
      ),
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    await service.getVipListingsPage(limit: 10);
    await service.getVipListingsPage(
      limit: 10,
      category: 'Запчасти',
      search: '81150-06C70',
    );

    expect(api.vipQueries.first.containsKey('search'), isFalse);
    expect(api.vipQueries.last['category'], 'Запчасти');
    expect(api.vipQueries.last['search'], '81150-06C70');
  });

  test('getVipListingsPage trusts dedicated server search response', () async {
    final api = _FakeListingsApi(
      listItems: <Map<String, dynamic>>[
        _listingMap(
          const <String>[],
          id: 'vip-smart-match',
          title: 'Ray-Ban',
          status: 'approved',
          promotions: const <String, dynamic>{
            'activeVip': <String, dynamic>{
              'type': 'vip',
              'title': 'VIP',
              'status': 'active',
              'endsAt': '2099-07-01T10:00:00.000Z',
              'costBonus': 150,
            },
          },
        ),
      ],
    );
    final service = ListingsService(api: api, mediaApi: _FakeMediaApi());

    final page = await service.getVipListingsPage(
      limit: 10,
      search: 'Рейбан',
    );

    expect(page.items.map((item) => item.id), <String>['vip-smart-match']);
    expect(api.vipQueries.single['search'], 'Рейбан');
  });
}

class _FakeListingsApi extends ListingsApi {
  _FakeListingsApi({
    this.listItems = const <Map<String, dynamic>>[],
    this.myListItems = const <Map<String, dynamic>>[],
    this.findByIdItems = const <String, Map<String, dynamic>>{},
  }) : super(ApiClient(tokenStorage: TokenStorage()));

  final List<Map<String, dynamic>> listItems;
  final List<Map<String, dynamic>> myListItems;
  final Map<String, Map<String, dynamic>> findByIdItems;
  final List<Map<String, dynamic>> listQueries = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> vipQueries = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> myListingsQueries = <Map<String, dynamic>>[];
  Map<String, dynamic> lastCreateBody = const <String, dynamic>{};
  Map<String, dynamic> lastUpdateBody = const <String, dynamic>{};
  String? lastIncrementViewListingId;
  String? lastIncrementViewUserId;
  final List<String> incrementViewDeviceIds = <String>[];
  int? incrementViewResultCount;
  int myListingsCalls = 0;
  Object? myListingsError;

  int get incrementViewCalls => incrementViewDeviceIds.length;

  @override
  Future<Map<String, dynamic>> create(Map<String, dynamic> body) async {
    lastCreateBody = Map<String, dynamic>.from(body);
    return <String, dynamic>{
      'listing': _listingMap(
        const <String>[],
        category: (body['category'] ?? 'Электроника').toString(),
        subcategory: (body['subcategory'] ?? 'Телефоны').toString(),
        clothesSize: body['clothes_size']?.toString(),
      ),
    };
  }

  @override
  Future<Map<String, dynamic>> update(
    String id,
    Map<String, dynamic> body,
  ) async {
    lastUpdateBody = Map<String, dynamic>.from(body);
    return <String, dynamic>{
      'listing': _listingMap(
        const <String>[],
        id: id,
        category: (body['category'] ?? 'Электроника').toString(),
        subcategory: (body['subcategory'] ?? 'Телефоны').toString(),
        clothesSize: body['clothes_size']?.toString(),
      ),
    };
  }

  @override
  Future<Map<String, dynamic>> getById(String listingId) async {
    return <String, dynamic>{
      'listing': findByIdItems[listingId] ??
          _listingMap(const <String>[], id: listingId),
    };
  }

  @override
  Future<Map<String, dynamic>> archive(
    String id, {
    String? status,
    String? note,
  }) async {
    return <String, dynamic>{
      'listing': _listingMap(
        const <String>[],
        id: id,
        status: status ?? 'archived',
      ),
    };
  }

  @override
  Future<Map<String, dynamic>> list({
    Map<String, dynamic>? queryParameters,
  }) async {
    final query = Map<String, dynamic>.from(queryParameters ?? const {});
    listQueries.add(query);
    final limit = (query['limit'] as int?) ?? int.tryParse('${query['limit']}');
    final cursor = (query['cursor'] ?? '').toString().trim();
    final start = cursor.isEmpty ? 0 : int.tryParse(cursor) ?? 0;
    final effectiveLimit = limit ?? listItems.length;
    final end = (start + effectiveLimit).clamp(0, listItems.length);
    final slice = listItems.sublist(start, end);
    return <String, dynamic>{
      'items': slice,
      'nextCursor': end < listItems.length ? '$end' : null,
      'hasMore': end < listItems.length,
    };
  }

  @override
  Future<Map<String, dynamic>> vipListings({
    int? limit,
    String? cursor,
    String? category,
    String? search,
  }) async {
    final query = <String, dynamic>{
      if (limit != null) 'limit': limit,
      if ((cursor ?? '').trim().isNotEmpty) 'cursor': cursor!.trim(),
      if ((category ?? '').trim().isNotEmpty) 'category': category!.trim(),
      if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
    };
    vipQueries.add(query);
    final start =
        (cursor ?? '').trim().isEmpty ? 0 : int.tryParse(cursor!) ?? 0;
    final effectiveLimit = limit ?? listItems.length;
    final end = (start + effectiveLimit).clamp(0, listItems.length);
    final slice = listItems.sublist(start, end);
    return <String, dynamic>{
      'items': slice,
      'nextCursor': end < listItems.length ? '$end' : null,
      'hasMore': end < listItems.length,
    };
  }

  @override
  Future<Map<String, dynamic>> myListings({
    String? status,
    int? limit,
    String? cursor,
  }) async {
    myListingsCalls += 1;
    myListingsQueries.add(<String, dynamic>{
      if ((status ?? '').trim().isNotEmpty) 'status': status!.trim(),
      if (limit != null) 'limit': limit,
      if ((cursor ?? '').trim().isNotEmpty) 'cursor': cursor!.trim(),
    });
    if (myListingsError != null) {
      throw myListingsError!;
    }
    final filtered = (status ?? '').trim().isEmpty
        ? myListItems
        : myListItems
            .where((item) => (item['status'] ?? '').toString() == status)
            .toList();
    final start =
        (cursor ?? '').trim().isEmpty ? 0 : int.tryParse(cursor!) ?? 0;
    final effectiveLimit = limit ?? filtered.length;
    final end = (start + effectiveLimit).clamp(0, filtered.length);
    final slice = filtered.sublist(start, end);
    return <String, dynamic>{
      'items': slice,
      'nextCursor': end < filtered.length ? '$end' : null,
      'hasMore': end < filtered.length,
    };
  }

  @override
  Future<Map<String, dynamic>> incrementView(
    String id, {
    String? viewerUserId,
    String? viewerDeviceId,
  }) async {
    lastIncrementViewListingId = id;
    lastIncrementViewUserId = viewerUserId;
    incrementViewDeviceIds.add(viewerDeviceId ?? '');
    return <String, dynamic>{
      'ok': true,
      if (incrementViewResultCount != null)
        'view_count': incrementViewResultCount,
    };
  }
}

class _DelayedMyListingsApi extends _FakeListingsApi {
  _DelayedMyListingsApi({
    required this.responseCompleter,
  });

  final Completer<Map<String, dynamic>> responseCompleter;

  @override
  Future<Map<String, dynamic>> myListings({
    String? status,
    int? limit,
    String? cursor,
  }) {
    myListingsCalls += 1;
    return responseCompleter.future;
  }
}

class _SwitchableDelayedMyListingsApi extends _FakeListingsApi {
  _SwitchableDelayedMyListingsApi({required super.myListItems});

  Completer<Map<String, dynamic>>? delayedResponse;

  @override
  Future<Map<String, dynamic>> myListings({
    String? status,
    int? limit,
    String? cursor,
  }) {
    final delayed = delayedResponse;
    if (delayed != null) {
      myListingsCalls += 1;
      return delayed.future;
    }
    return super.myListings(status: status, limit: limit, cursor: cursor);
  }
}

class _FakeMediaApi extends MediaApi {
  _FakeMediaApi({this.failIndexes = const <int>{}})
      : super(ApiClient(tokenStorage: TokenStorage()));

  final Set<int> failIndexes;
  int uploadCalls = 0;
  final List<int> sortOrders = <int>[];

  @override
  Future<Map<String, dynamic>> uploadListingPhoto({
    required String listingId,
    required Uint8List bytes,
    required String fileName,
    required String contentType,
    int? sortOrder,
  }) async {
    final currentIndex = uploadCalls;
    uploadCalls += 1;
    if (sortOrder != null) {
      sortOrders.add(sortOrder);
    }
    if (failIndexes.contains(currentIndex)) {
      throw const ApiException(
          'Не удалось загрузить фото. Попробуйте ещё раз.');
    }
    return <String, dynamic>{
      'listing': _listingMap(
        List<String>.generate(
          currentIndex + 1,
          (i) => 'https://cdn.example.com/$i.jpg',
        ),
        status: 'approved',
        publishedAt: '2026-06-19T10:00:10.000Z',
      ),
    };
  }
}

Map<String, dynamic> _listingMap(
  List<String> photoUrls, {
  String id = 'listing-1',
  String status = 'pending',
  String ownerId = 'user-1',
  String? publishedAt,
  String createdAt = '2026-06-19T10:00:00.000Z',
  String updatedAt = '2026-06-19T10:00:00.000Z',
  int viewCount = 0,
  int favoriteCount = 0,
  String category = 'Электроника',
  String subcategory = 'Телефоны',
  String? clothesSize,
  String title = 'Товар',
  String? oemPartNumber,
  int price = 1000,
  CarSpecs? car,
  Map<String, dynamic>? promotions,
}) =>
    <String, dynamic>{
      'id': id,
      'owner_id': ownerId,
      'title': title,
      'description': 'Описание',
      'category': category,
      'subcategory': subcategory,
      'clothes_size': clothesSize,
      if (oemPartNumber != null) 'oem_part_number': oemPartNumber,
      'price': price,
      'city': 'Москва',
      'address': 'Москва',
      'phone': '+79990000000',
      'phone_hidden': false,
      'status': status,
      'published_at': publishedAt,
      'created_at': DateTime.parse(createdAt).toIso8601String(),
      'updated_at': DateTime.parse(updatedAt).toIso8601String(),
      'view_count': viewCount,
      'favorites_count': favoriteCount,
      'promotions': promotions ?? const <String, dynamic>{},
      'delivery': const <String, bool>{'pickup': true},
      if (car != null) 'car': car.toMap(),
      'owner': <String, dynamic>{'id': ownerId},
      'photo_urls': photoUrls,
      'photo_items': [
        for (var i = 0; i < photoUrls.length; i++)
          <String, dynamic>{
            'id': 'photo-$i',
            'url': photoUrls[i],
            'sort_order': i,
          },
      ],
    };

Future<List<File>> _createPhotos(int count) async {
  final files = <File>[];
  final prefix = DateTime.now().microsecondsSinceEpoch;
  for (var i = 0; i < count; i++) {
    final file = File(
      '${Directory.systemTemp.path}/atta-listing-$prefix-$i.jpg',
    );
    final image = img.Image(width: 320, height: 240);
    img.fill(image, color: img.ColorRgb8(150 + i, 180, 200));
    await file.writeAsBytes(img.encodeJpg(image, quality: 95));
    files.add(file);
  }
  return files;
}

Future<void> _deleteFiles(List<File> files) async {
  for (final file in files) {
    if (await file.exists()) {
      await file.delete();
    }
  }
}
