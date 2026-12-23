import 'dart:async';

import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/invite_service.dart';

/// Saves the joined list only once [answer] completes, like a server on a slow connection.
class SlowInvites implements InviteService {
  SlowInvites(this._services);
  final AppServices _services;
  final Completer<void> answer = Completer<void>();
  bool asked = false;

  @override
  Future<RedeemResult> redeemInvite(String code) async {
    asked = true;
    await answer.future;
    final ShoppingList list = await _services.listRepository.create('Family Shop');
    return RedeemResult(householdId: 'h1', listId: list.id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class SlowInviteServices extends AppServices {
  @override
  late final SlowInvites inviteService = SlowInvites(this);
}
