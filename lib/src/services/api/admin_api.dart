import 'dart:typed_data';

import 'package:atta/src/services/api/api_client.dart';

class AdminApi {
  const AdminApi(this.client);

  final ApiClient client;

  Future<Map<String, dynamic>> dashboardStats() async {
    final response = await client.get(
      '/admin/dashboard/stats',
      authorized: true,
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> dashboardMetrics(Set<String> scopes) async {
    final response = await client.get(
      '/admin/dashboard/metrics',
      authorized: true,
      queryParameters: {'scopes': scopes.join(',')},
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> appDownloads() async {
    final response = await client.get(
      '/admin/dashboard/app-downloads',
      authorized: true,
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> serverStatus() async {
    final response = await client.get(
      '/admin/server-status',
      authorized: true,
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> zeroResultSearches(
      {String period = 'month',
      String search = '',
      int limit = 30,
      String? cursor}) async {
    final response = await client.get('/admin/analytics/zero-result-searches',
        authorized: true,
        queryParameters: {
          'period': period,
          if (search.trim().isNotEmpty) 'search': search.trim(),
          'limit': limit,
          if ((cursor ?? '').trim().isNotEmpty) 'cursor': cursor!.trim(),
        });
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> allSearches(
      {String period = 'month',
      String search = '',
      int limit = 30,
      String? cursor}) async {
    final response = await client.get('/admin/analytics/all-searches',
        authorized: true,
        queryParameters: {
          'period': period,
          if (search.trim().isNotEmpty) 'search': search.trim(),
          'limit': limit,
          if ((cursor ?? '').trim().isNotEmpty) 'cursor': cursor!.trim(),
        });
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> searchOccurrences({
    required String normalizedQuery,
    required bool allSearches,
    required String period,
    String? cursor,
  }) async {
    final response = await client.get('/admin/analytics/search-occurrences',
        authorized: true,
        queryParameters: {
          'normalizedQuery': normalizedQuery,
          'allSearches': '$allSearches',
          'period': period,
          if ((cursor ?? '').isNotEmpty) 'cursor': cursor,
        });
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> repeatedMessages() async {
    final response = await client.get('/admin/analytics/repeated-messages',
        authorized: true);
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> popularCategories(
      {String period = 'month'}) async {
    final response = await client.get('/admin/analytics/popular-categories',
        authorized: true, queryParameters: {'period': period});
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> zeroViewListings(
      {String period = 'all', String sort = 'oldest'}) async {
    final response = await client.get('/admin/analytics/zero-view-listings',
        authorized: true, queryParameters: {'period': period, 'sort': sort});
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> users({
    int? limit,
    String? cursor,
    String? search,
  }) async {
    final response = await client.get(
      '/admin/users',
      authorized: true,
      queryParameters: {
        if (limit != null) 'limit': '$limit',
        if (cursor != null && cursor.trim().isNotEmpty) 'cursor': cursor.trim(),
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> userRegistrationStats({
    int? year,
    String? from,
    String? to,
  }) async {
    final response = await client.get(
      '/admin/users/registration-stats',
      authorized: true,
      queryParameters: {
        if (year != null) 'year': '$year',
        if (from != null) 'from': from,
        if (to != null) 'to': to,
      },
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> onlineUsers() async {
    final response = await client.get('/admin/online-users', authorized: true);
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> todayVisits() async {
    final response = await client.get('/admin/today-visits', authorized: true);
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> userById(String userId) async {
    final response = await client.get('/admin/users/$userId', authorized: true);
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> deleteUser(String userId) async {
    final response =
        await client.delete('/admin/users/$userId', authorized: true);
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> sendSupportMessageToUser({
    required String userId,
    required String message,
    required String idempotencyKey,
  }) async {
    final response = await client.post(
      '/admin/users/${Uri.encodeComponent(userId)}/support-message',
      authorized: true,
      body: {
        'message': message.trim(),
        'idempotencyKey': idempotencyKey.trim(),
      },
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> blocks({
    String? status,
    int? limit,
    String? cursor,
  }) async {
    final response = await client.get(
      '/admin/blocks',
      queryParameters: {
        if (status != null && status.trim().isNotEmpty) 'status': status.trim(),
        if (limit != null) 'limit': '$limit',
        if (cursor != null && cursor.trim().isNotEmpty) 'cursor': cursor.trim(),
      },
      authorized: true,
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> blockUser(
    String userId, {
    required String duration,
    required String reason,
    String? internalNote,
    String? listingId,
    String? endsAt,
    bool banPhoneIdentity = false,
  }) async {
    final response = await client.post(
      '/admin/users/$userId/block',
      body: {
        'duration': duration,
        'reason': reason.trim(),
        if (internalNote != null && internalNote.trim().isNotEmpty)
          'internal_note': internalNote.trim(),
        if (listingId != null && listingId.trim().isNotEmpty)
          'listing_id': listingId.trim(),
        if (endsAt != null && endsAt.trim().isNotEmpty)
          'ends_at': endsAt.trim(),
        'ban_phone_identity': banPhoneIdentity,
      },
      authorized: true,
    );
    return _mutationResponseMap(response);
  }

  Future<Map<String, dynamic>> unblock(String blockId, {String? reason}) async {
    final response = await client.post(
      '/admin/blocks/$blockId/unblock',
      body: {
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
      authorized: true,
    );
    return _mutationResponseMap(response);
  }

  Future<Map<String, dynamic>> updateBlock(
    String blockId, {
    String? endsAt,
    bool? permanent,
    String? internalNote,
    String? reason,
  }) async {
    final response = await client.patch(
      '/admin/blocks/$blockId',
      body: {
        if (endsAt != null && endsAt.trim().isNotEmpty)
          'ends_at': endsAt.trim(),
        if (permanent != null) 'permanent': permanent,
        if (internalNote != null) 'internal_note': internalNote.trim(),
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
      authorized: true,
    );
    return _mutationResponseMap(response);
  }

  Map<String, dynamic> _mutationResponseMap(dynamic response) {
    if (response is Map) {
      return Map<String, dynamic>.from(response);
    }
    return <String, dynamic>{'ok': true};
  }

  Future<Map<String, dynamic>> listings({
    String? status,
    int? limit,
    String? cursor,
  }) =>
      listingsFiltered(status: status, limit: limit, cursor: cursor);

  Future<Map<String, dynamic>> listingsFiltered({
    String? status,
    String? period,
    String? search,
    int? limit,
    String? cursor,
  }) async {
    final response = await client.get(
      '/admin/listings',
      queryParameters: {
        if (status != null && status.trim().isNotEmpty) 'status': status,
        if (period != null && period.trim().isNotEmpty) 'period': period,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (limit != null) 'limit': '$limit',
        if (cursor != null && cursor.trim().isNotEmpty) 'cursor': cursor.trim(),
      },
      authorized: true,
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> deletedUsers({
    String? period,
    int? limit,
    String? cursor,
  }) async {
    final response = await client.get(
      '/admin/users/deleted',
      authorized: true,
      queryParameters: {
        if (period != null && period.trim().isNotEmpty) 'period': period,
        if (limit != null) 'limit': '$limit',
        if (cursor != null && cursor.trim().isNotEmpty) 'cursor': cursor.trim(),
      },
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> approveListing(String listingId) async {
    final response = await client.patch(
      '/admin/listings/$listingId/approve',
      authorized: true,
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> rejectListing(
    String listingId, {
    String? reason,
    String? moderationNote,
  }) async {
    final response = await client.patch(
      '/admin/listings/$listingId/reject',
      body: {
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
        if (moderationNote != null && moderationNote.trim().isNotEmpty)
          'moderation_note': moderationNote.trim(),
      },
      authorized: true,
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> archiveListing(
    String listingId, {
    String? status,
    String? note,
  }) async {
    final response = await client.patch(
      '/admin/listings/$listingId/archive',
      body: {
        if (status != null && status.trim().isNotEmpty) 'status': status.trim(),
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
      authorized: true,
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> deleteListing(
    String listingId, {
    String? reason,
    String? moderationNote,
  }) async {
    final response = await client.delete(
      '/admin/listings/$listingId',
      body: {
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
        if (moderationNote != null && moderationNote.trim().isNotEmpty)
          'moderation_note': moderationNote.trim(),
      },
      authorized: true,
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> permanentlyDeleteListing(
    String listingId,
  ) async {
    final response = await client.delete(
      '/admin/listings/$listingId/permanent',
      authorized: true,
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> reports({int? limit, String? cursor}) async {
    final response = await client.get(
      '/admin/reports',
      authorized: true,
      queryParameters: {
        if (limit != null) 'limit': '$limit',
        if (cursor != null && cursor.trim().isNotEmpty) 'cursor': cursor.trim(),
      },
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> support() async {
    final response = await client.get('/admin/support', authorized: true);
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> promotions({
    String? status,
    String? type,
    String? userId,
    String? listingId,
    int? limit,
    String? cursor,
  }) async {
    final response = await client.get(
      '/admin/promotions',
      authorized: true,
      queryParameters: {
        if (status != null && status.trim().isNotEmpty) 'status': status.trim(),
        if (type != null && type.trim().isNotEmpty) 'type': type.trim(),
        if (userId != null && userId.trim().isNotEmpty) 'userId': userId.trim(),
        if (listingId != null && listingId.trim().isNotEmpty)
          'listingId': listingId.trim(),
        if (limit != null) 'limit': '$limit',
        if (cursor != null && cursor.trim().isNotEmpty) 'cursor': cursor.trim(),
      },
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> promotionsSummary() async {
    final response = await client.get(
      '/admin/promotions/summary',
      authorized: true,
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> cancelPromotion(String promotionId) async {
    final response = await client.patch(
      '/admin/promotions/$promotionId/cancel',
      authorized: true,
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> wallets({int? limit, String? cursor}) async {
    final response = await client.get(
      '/admin/wallets',
      authorized: true,
      queryParameters: {
        if (limit != null) 'limit': '$limit',
        if (cursor != null && cursor.trim().isNotEmpty) 'cursor': cursor.trim(),
      },
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> walletTransactions({
    String? type,
    String? reason,
    String? userId,
    int? limit,
    String? cursor,
  }) async {
    final response = await client.get(
      '/admin/wallet-transactions',
      authorized: true,
      queryParameters: {
        if (type != null && type.trim().isNotEmpty) 'type': type.trim(),
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
        if (userId != null && userId.trim().isNotEmpty) 'userId': userId.trim(),
        if (limit != null) 'limit': '$limit',
        if (cursor != null && cursor.trim().isNotEmpty) 'cursor': cursor.trim(),
      },
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> bonusAnalytics({
    String? period,
    String? from,
    String? to,
  }) async {
    final response = await client.get(
      '/admin/analytics/bonuses',
      authorized: true,
      queryParameters: {
        if (period != null && period.trim().isNotEmpty) 'period': period.trim(),
        if (from != null && from.trim().isNotEmpty) 'from': from.trim(),
        if (to != null && to.trim().isNotEmpty) 'to': to.trim(),
      },
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> raffleSummary(
          {required String from,
          required String to,
          required String ticketPrice}) async =>
      Map<String, dynamic>.from(await client.get('/admin/raffle/summary',
          authorized: true,
          queryParameters: {
            'from': from,
            'to': to,
            'ticketPrice': ticketPrice
          }) as Map);

  Future<Map<String, dynamic>> raffleRegistrations({
    String? from,
    String? to,
    String? asOf,
    int start = 1,
    int limit = 50,
  }) async =>
      Map<String, dynamic>.from(await client.get('/admin/raffle/registrations',
          authorized: true,
          queryParameters: {
            if (from != null) 'from': from,
            if (to != null) 'to': to,
            if (asOf != null) 'asOf': asOf,
            'start': '$start',
            'limit': '$limit',
          }) as Map);

  Future<Map<String, dynamic>> raffleParticipants(
          {required String from,
          required String to,
          required String ticketPrice,
          int limit = 30,
          String? cursor}) async =>
      Map<String, dynamic>.from(await client.get('/admin/raffle/participants',
          authorized: true,
          queryParameters: {
            'from': from,
            'to': to,
            'ticketPrice': ticketPrice,
            'limit': '$limit',
            if (cursor != null) 'cursor': cursor
          }) as Map);

  Future<Map<String, dynamic>> raffleTickets(
          {required String from,
          required String to,
          required String ticketPrice,
          int limit = 50,
          String? cursor,
          String? search}) async =>
      Map<String, dynamic>.from(await client
          .get('/admin/raffle/tickets', authorized: true, queryParameters: {
        'from': from,
        'to': to,
        'ticketPrice': ticketPrice,
        'limit': '$limit',
        if (cursor != null) 'cursor': cursor,
        if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
      }) as Map);

  Future<Map<String, dynamic>> freezeRaffle({
    required String from,
    required String to,
    required String ticketPrice,
  }) async =>
      Map<String, dynamic>.from(await client.post(
        '/admin/raffle/freeze',
        authorized: true,
        body: {'from': from, 'to': to, 'ticketPrice': ticketPrice},
      ) as Map);

  Future<Map<String, dynamic>> raffleSnapshotParticipants({
    required String snapshotId,
    int limit = 30,
    String? cursor,
  }) async =>
      Map<String, dynamic>.from(await client.get(
        '/admin/raffle/participants',
        authorized: true,
        queryParameters: {
          'snapshotId': snapshotId,
          'limit': '$limit',
          if (cursor != null) 'cursor': cursor,
        },
      ) as Map);

  Future<Map<String, dynamic>> raffleSnapshotTickets({
    required String snapshotId,
    int limit = 50,
    String? cursor,
    String? search,
  }) async =>
      Map<String, dynamic>.from(await client.get(
        '/admin/raffle/tickets',
        authorized: true,
        queryParameters: {
          'snapshotId': snapshotId,
          'limit': '$limit',
          if (cursor != null) 'cursor': cursor,
          if ((search ?? '').trim().isNotEmpty) 'search': search!.trim(),
        },
      ) as Map);

  Future<String> raffleSnapshotExportToFile({
    required String snapshotId,
    required String format,
  }) =>
      client.downloadAuthorizedFile(
        '/admin/raffle/export',
        fileName: 'raffle-$format.csv',
        queryParameters: {'snapshotId': snapshotId, 'format': format},
      );

  Future<Uint8List> raffleSnapshotExport({
    required String snapshotId,
    required String format,
  }) =>
      client.getAuthorizedBytes(
        '/admin/raffle/export',
        queryParameters: {'snapshotId': snapshotId, 'format': format},
      );

  Future<String> raffleSnapshotPrintPdfToFile({required String snapshotId}) =>
      client.downloadAuthorizedFile(
        '/admin/raffle/print.pdf',
        fileName: 'raffle-tickets.pdf',
        queryParameters: {'snapshotId': snapshotId},
      );

  Future<Uint8List> raffleSnapshotPrintPdf({required String snapshotId}) =>
      client.getAuthorizedBytes(
        '/admin/raffle/print.pdf',
        queryParameters: {'snapshotId': snapshotId},
      );

  Future<Uint8List> rafflePrintPdfRange({
    required String from,
    required String to,
    required String ticketPrice,
    required String fromTicket,
    required String toTicket,
    String? snapshotId,
  }) =>
      client.getAuthorizedBytes('/admin/raffle/print.pdf', queryParameters: {
        if (snapshotId != null)
          'snapshotId': snapshotId
        else ...{
          'from': from,
          'to': to,
          'ticketPrice': ticketPrice,
        },
        'fromTicket': fromTicket,
        'toTicket': toTicket,
      });

  Future<String> rafflePrintPdfRangeToFile({
    required String from,
    required String to,
    required String ticketPrice,
    required String fromTicket,
    required String toTicket,
    String? snapshotId,
  }) =>
      client.downloadAuthorizedFile(
        '/admin/raffle/print.pdf',
        fileName: 'raffle-tickets-$fromTicket-$toTicket.pdf',
        queryParameters: {
          if (snapshotId != null)
            'snapshotId': snapshotId
          else ...{
            'from': from,
            'to': to,
            'ticketPrice': ticketPrice,
          },
          'fromTicket': fromTicket,
          'toTicket': toTicket,
        },
      );

  Future<Uint8List> raffleExport(
          {required String from,
          required String to,
          required String ticketPrice,
          required String format}) =>
      client.getAuthorizedBytes('/admin/raffle/export', queryParameters: {
        'from': from,
        'to': to,
        'ticketPrice': ticketPrice,
        'format': format
      });

  Future<String> raffleExportToFile(
          {required String from,
          required String to,
          required String ticketPrice,
          required String format}) =>
      client.downloadAuthorizedFile('/admin/raffle/export',
          fileName: 'raffle-$format.csv',
          queryParameters: {
            'from': from,
            'to': to,
            'ticketPrice': ticketPrice,
            'format': format
          });

  Future<Uint8List> rafflePrintPdf(
          {required String from,
          required String to,
          required String ticketPrice}) =>
      client.getAuthorizedBytes('/admin/raffle/print.pdf', queryParameters: {
        'from': from,
        'to': to,
        'ticketPrice': ticketPrice,
      });

  Future<String> rafflePrintPdfToFile(
          {required String from,
          required String to,
          required String ticketPrice}) =>
      client.downloadAuthorizedFile('/admin/raffle/print.pdf',
          fileName: 'raffle-tickets.pdf',
          queryParameters: {
            'from': from,
            'to': to,
            'ticketPrice': ticketPrice,
          });

  Future<Map<String, dynamic>> pointsPurchasesSummary({
    String? from,
    String? to,
    String? search,
  }) async {
    final response = await client.get(
      '/admin/payments/points-purchases/summary',
      authorized: true,
      queryParameters: {
        if (from != null && from.trim().isNotEmpty) 'from': from.trim(),
        if (to != null && to.trim().isNotEmpty) 'to': to.trim(),
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> pointsPurchases({
    String? from,
    String? to,
    String? search,
    int? limit,
    String? cursor,
  }) async {
    final response = await client.get(
      '/admin/payments/points-purchases',
      authorized: true,
      queryParameters: {
        if (from != null && from.trim().isNotEmpty) 'from': from.trim(),
        if (to != null && to.trim().isNotEmpty) 'to': to.trim(),
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (limit != null) 'limit': '$limit',
        if (cursor != null && cursor.trim().isNotEmpty) 'cursor': cursor.trim(),
      },
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> referralSummary({
    String? period,
    String? from,
    String? to,
  }) async {
    final response = await client.get(
      '/admin/referrals/summary',
      authorized: true,
      queryParameters: {
        if (period != null && period.trim().isNotEmpty) 'period': period.trim(),
        if (from != null && from.trim().isNotEmpty) 'from': from.trim(),
        if (to != null && to.trim().isNotEmpty) 'to': to.trim(),
      },
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> referrals({
    String? period,
    String? from,
    String? to,
    String? search,
    String? userId,
    int? limit,
    String? cursor,
  }) async {
    final response = await client.get(
      '/admin/referrals',
      authorized: true,
      queryParameters: {
        if (period != null && period.trim().isNotEmpty) 'period': period.trim(),
        if (from != null && from.trim().isNotEmpty) 'from': from.trim(),
        if (to != null && to.trim().isNotEmpty) 'to': to.trim(),
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (userId != null && userId.trim().isNotEmpty) 'userId': userId.trim(),
        if (limit != null) 'limit': '$limit',
        if (cursor != null && cursor.trim().isNotEmpty) 'cursor': cursor.trim(),
      },
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<Map<String, dynamic>> userReferrals(
    String userId, {
    String? period,
    String? from,
    String? to,
  }) async {
    final response = await client.get(
      '/admin/users/${Uri.encodeComponent(userId)}/referrals',
      authorized: true,
      queryParameters: {
        if (period != null && period.trim().isNotEmpty) 'period': period.trim(),
        if (from != null && from.trim().isNotEmpty) 'from': from.trim(),
        if (to != null && to.trim().isNotEmpty) 'to': to.trim(),
      },
    );
    return Map<String, dynamic>.from(response as Map);
  }
}
