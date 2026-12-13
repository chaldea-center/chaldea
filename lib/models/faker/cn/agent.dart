import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:encrypter_plus/encrypter_plus.dart';
import 'package:pointycastle/pointycastle.dart';
import 'package:uuid/uuid.dart';

import 'package:chaldea/models/gamedata/mst_data.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/models/userdata/version.dart';
import 'package:chaldea/packages/logger.dart';
import 'package:chaldea/utils/extension.dart';

import '../quiz/crypt_data.dart';
import '../shared/agent.dart';
import 'network.dart';

class BiliSdkLoginException implements Exception {
  final String message;

  const BiliSdkLoginException(this.message);

  @override
  String toString() => message;
}

class FakerAgentCN extends FakerAgent<FRequestCN, AutoLoginDataCN, NetworkManagerCN> {
  @override
  Future<FResponse> coinRoomPut({required Map<int, int> items}) {
    return _acPhp(
      key: 'coinroomput',
      nid: 'coin_room_put',
      params2: {
        'itemData': jsonEncode([
          for (final entry in items.entries) {'id': entry.key, 'num': entry.value},
        ]),
      },
    );
  }

  FakerAgentCN({required super.network});
  FakerAgentCN.s({required GameTop gameTop, required AutoLoginDataCN user})
    : super(
        network: NetworkManagerCN(gameTop: gameTop.copy(), user: user),
      );

  String get host => switch (network.user.gameServer) {
    BiliGameServer.android => 'https://le1-bili-fate.bilibiligame.net',
    BiliGameServer.ios => 'https://le1-ios-fate.bilibiligame.net',
    BiliGameServer.uo => 'https://line1-ts-uo-fate.bilibiligame.net',
  };

  @override
  AutoLoginDataCN get user => network.user;

  DateTime _appStartTime = DateTime.now();
  String rguid = '';
  String usk = '';
  String sguid = '';
  int sgtype = 2;
  String sgtag = ''; // 20170101, fgo register time
  List<String> encryptApi = [];

  static const developmentAuthCode = 'aK8mTxBJCwZyxBjNJSKA5xCWL7zKtgZEQNiZmffXUbyQd5aLun';
  static const _sdkLoginHost = 'line1-sdk-center-login-sh.biligame.net';
  static const _kApkData = (
    appKey: "a4e39619a09d49e9aead9b820980013a",
    apkSign: "4502a02a00395dec05a4134ad593224d", // apk MD5 from `./apksigner verify --print-certs xxx.apk`
    versionCode: 225,
    appVer: "2.106.1",
  );

  // login by account & passwd
  // always use android configuration
  Future<void> biliSdkLogin({required String password}) async {
    final cipherData = await _issueCipherV3();
    await _externalLoginV3(cipherData.cipherHash, cipherData.cipherKey, password);
  }

  Future<Map<String, Object?>> _readBiliSdkResponse(FRequestCN request) async {
    final response = (await request.beginRequest()).rawResponse;
    final data = response.data;
    Object? result = data;
    if (data is String) {
      try {
        result = jsonDecode(data);
      } on FormatException {
        // Keep non-JSON responses available as the original error text.
      }
    }
    if (result is Map<String, Object?>) {
      final code = result['code'];
      final needCaptcha = result['need_captch'];
      if (code == 200007 || code == '200007' || needCaptcha == 1 || needCaptcha == '1' || needCaptcha == true) {
        throw const BiliSdkLoginException('need captcha');
      }
      final status = response.statusCode ?? 0;
      if ((code == 0 || code == '0') && status >= 200 && status < 300) return result;
    }
    if (data == null || data == '') throw BiliSdkLoginException('HTTP ${response.statusCode}');
    throw BiliSdkLoginException(data is String ? data : jsonEncode(data));
  }

  Map<String, dynamic> _getSdkBaseParams() {
    return {
      "cur_buvid": user.buvid,
      "sdk_type": 1,
      "merchant_id": 1,
      "platform": 3,
      "apk_sign": _kApkData.apkSign,
      "platform_type": 3,
      "old_buvid": user.buvid,
      "udid": user.buvid,
      "app_id": 112,
      "game_id": 112,
      "timestamp": DateTime.now().millisecondsSinceEpoch,
      "version_code": _kApkData.versionCode,
      "bd_id": user.bdid,
      "server_id": 248,
      "version": 3,
      "domain_switch_count": 0,
      "app_ver": _kApkData.appVer,
      "domain": _sdkLoginHost,
      "original_domain": "https://$_sdkLoginHost",
      "sdk_log_type": 1,
      "current_env": 0,
      "sdk_ver": "6.12.0",
      "channel_id": 1,
    };
  }

  Map<String, dynamic> _getSdkHeaders() {
    return {
      HttpHeaders.hostHeader: _sdkLoginHost,
      // 'x-game-request-id': '',
      HttpHeaders.acceptHeader: '*/*',
      HttpHeaders.userAgentHeader: 'Mozilla/5.0 BSGameSDK',
      HttpHeaders.contentTypeHeader: Headers.formUrlEncodedContentType,
    };
  }

  Map<String, Object> _sdkSign(Map<String, Object> params) {
    const _excludeKeys = ['sign']; // token, feign_sign, item_desc, item_name
    final keys = params.keys.where((e) => !_excludeKeys.contains(e)).toList();
    keys.sort();
    final vals = [for (final k in keys) params[k]!];
    params['sign'] = md5.convert(utf8.encode(vals.join('') + _kApkData.appKey)).toString();
    return params;
  }

  Future<({String cipherHash, String cipherKey})> _issueCipherV3() async {
    Map<String, dynamic> params = _sdkSign({
      ..._getSdkBaseParams(),
      "cipher_type": "bili_login_rsa", //
    });
    // print('sdk login data=\n${JsonEncoder.withIndent('  ').convert(params)}');

    final request = FRequestCN(
      network: network,
      path: 'https://$_sdkLoginHost/api/external/issue/cipher/v3',
      key: 'api_issue_cipher',
    );
    request.form.addFromMap(Map.from(params));
    request.headers = _getSdkHeaders();
    final apiResult = await _readBiliSdkResponse(request);
    final cipherHash = apiResult['hash'];
    final cipherKey = apiResult['cipher_key'];
    if (cipherHash is! String || cipherHash.isEmpty || cipherKey is! String || cipherKey.isEmpty) {
      throw const BiliSdkLoginException('cipher params missing');
    }
    return (cipherHash: cipherHash, cipherKey: cipherKey);
  }

  Future<void> _externalLoginV3(String cipherHash, String cipherKey, String password) async {
    final encrypter = Encrypter(RSA(publicKey: RSAKeyParser().parse(cipherKey) as RSAPublicKey));
    final encryptPwd = encrypter.encrypt(cipherHash + password).base64;

    Map<String, Object> params = _sdkSign({
      ..._getSdkBaseParams(),
      //
      "user_id": user.biliUserId,
      "pwd": encryptPwd,
    });

    final request = FRequestCN(
      network: network,
      path: 'https://$_sdkLoginHost/api/external/login/v3',
      key: 'api_external_login',
    );
    request.form.addFromMap(Map.from(params));
    request.headers = _getSdkHeaders();
    final apiResult = await _readBiliSdkResponse(request);
    final uid = apiResult['uid'];
    final username = apiResult['uname'];
    final accessToken = apiResult['access_key'];
    if (uid is! int || uid <= 0 || username is! String || accessToken is! String || accessToken.isEmpty) {
      throw const BiliSdkLoginException('login info missing or incorrect');
    }
    user.uid = uid;
    user.username = username;
    user.accessToken = accessToken;
  }

  Future<FResponse> _member() async {
    network.cookies.clear();
    _appStartTime = DateTime.now().subtract(Duration(seconds: 30));
    final request = FRequestCN(
      network: network,
      path: '$host//rongame_beta/rgfate/60_member/member.php',
      key: 'member',
    );
    final params = <String, Object>{
      "deviceid": "",
      "t": "22360",
      "v": "1.0.1",
      "s": "1",
      "mac": "00000000000000E0",
      "os": "",
      "ptype": "",
      "imei": "aaaaa",
      "username": "lv9999", //
      "type": "login",
      "password": "111111",
      "rksdkid": "1",
      "rkchannel": user.rkchannel,
      "cPlat": user.cPlat,
      "uPlat": user.uPlat,
      "appVer": network.gameTop.appVer,
      "dateVer": network.gameTop.dataVer, // init value is same as dataVer
      "lastAccessTime": getNowTimestamp(),
      "developmentAuthCode": developmentAuthCode,
      "idempotencyKey": const Uuid().v4(),
      "version": network.gameTop.dataVer,
      "dataVer": network.gameTop.dataVer,
    };
    request.form.addFromMap(params);
    final resp = await request.beginRequestAndCheckError('gamedata');
    final success = resp.data.getResponse('gamedata').success!;
    network.gameTop
      ..dataVer = success['version'] as int
      ..dateVer = success['version'] as int;
    return resp;
  }

  Future<FResponse> _loginToMemberCenter() async {
    final request = FRequestCN(
      network: network,
      path: '$host/rongame_beta/rgfate/60_member/logintomembercenter.php',
      key: 'logintomembercenter',
    );
    final params = <String, Object>{
      "deviceid": "",
      "t": "22360",
      "v": "1.0.1",
      "s": "1",
      "mac": "00000000000000E0",
      "os": "",
      "ptype": "",
      "imei": "aaaaa",
      "rksdkid": "1",
      "username": user.username, // Android uses bilibili username, iOS uses "userName"
      if (user.isAndroidDevice) "bundleid": "com.bilibili.fatego", // android only
      "type": "token",
      "rkuid": user.uid,
      "access_token": user.accessToken,
      "rkchannel": user.rkchannel,
      "cPlat": user.cPlat,
      "uPlat": user.uPlat,
      "appVer": network.gameTop.appVer,
      "dateVer": network.gameTop.dataVer, // init value is same as dataVer
      "lastAccessTime": getNowTimestamp(),
      "developmentAuthCode": developmentAuthCode,
      "idempotencyKey": const Uuid().v4(),
      "version": network.gameTop.dataVer,
      "dataVer": network.gameTop.dataVer,
    };
    request.form.addFromMap(params);
    final resp = await request.beginRequestAndCheckError('login_to_membercenter');
    final success = resp.data.getResponse('login_to_membercenter').success!;
    // assetbundle, assetbundleKey
    network.gameTop
      ..dataVer = success['dataVer'] as int
      ..dateVer = success['dateVer'] as int;
    rguid = success['rguid'];
    usk = success['rgusk'];
    return resp;
  }

  Future<FResponse> _login() async {
    // has Set-Cookie
    final request = FRequestCN(network: network, path: '$host/rongame_beta/rgfate/60_1001/login.php', key: 'login');
    final params = <String, Object>{
      "deviceid": user.deviceId,
      "os": user.getOS(),
      "ptype": user.getPtype(),
      "rgsid": 1001,
      "rguid": rguid,
      "rgusk": usk,
      "idfa": "",
      "v": "1.0.1",
      "mac": "0",
      "imei": "",
      "type": "login",
      "nickname": user.nickname,
      "rkchannel": user.rkchannel,
      "cPlat": user.cPlat,
      "uPlat": user.uPlat,
      "assetbundleFolder": "",
      "appVer": network.gameTop.appVer,
      "dateVer": network.gameTop.dateVer,
      "lastAccessTime": getNowTimestamp(),
      "developmentAuthCode": developmentAuthCode,
      "idempotencyKey": const Uuid().v4(),
      "userAgent": 1,
      "t": 20399,
      "s": 1,
      "rksdkid": 1,
      "dataVer": network.gameTop.dataVer,
    };
    request.form.addFromMap(params);
    final resp = await request.beginRequestAndCheckError('');
    final success = resp.data.getResponse('').success!;
    assert(success['type'] == 'login', success);
    user.nickname = success['nickname'] ?? user.nickname;
    sguid = success['sguid'];
    sgtype = success['sgtype'];
    sgtag = success['sgtag'];
    usk = CryptData.encryptMD5Usk(success['sgusk']);
    // userGame updated too
    return resp;
  }

  Future<FResponse> _acPhp({
    required String key,
    required String nid,
    Map<String, Object>? params1,
    Map<String, Object>? params2,
    Map<String, Object>? params3,
    Map<String, Object>? params4,
    Duration? sendDelay,
  }) async {
    // _clientLocalTime added in 2.129.0
    double _clientLocalTime = DateTime.now().difference(_appStartTime).inMicroseconds / 1000_000;
    // has Set-Cookie
    final request = FRequestCN(
      network: network,
      path:
          '$host/rongame_beta/rgfate/60_1001/ac.php?_userId=$sguid&_key=$key&_clientLocalTime=${_clientLocalTime.toStringAsFixed(5)}',
      key: key,
    );
    if (sendDelay != null) request.sendDelay = sendDelay;
    Map<String, Object> params = <String, Object>{
      ...?params1,
      "ac": "action",
      "key": key,
      "deviceid": user.deviceId,
      "os": user.getOS(),
      "ptype": user.getPtype(),
      "usk": usk,
      "umk": "",
      "rgsid": 1001,
      "rkchannel": user.rkchannel,
      "cPlat": user.cPlat,
      "uPlat": user.uPlat,
      ...?params2,
      "userId": sguid,
      "appVer": network.gameTop.appVer,
      "dateVer": network.gameTop.dateVer,
      "lastAccessTime": getNowTimestamp() + request.sendDelay.inSeconds,
      "developmentAuthCode": developmentAuthCode,
      "idempotencyKey": const Uuid().v4(),
      ...?params3,
      "userAgent": 1,
      ...?params4,
      "dataVer": network.gameTop.dataVer,
    };
    for (final (k, v) in params.items) {
      if (v is! int && v is! String && v is! double && v is! bool) {
        print("[$key]: $k: Invalid value type \"${v.runtimeType}\"($v)");
      }
    }
    request.form.addFromMap(params);
    final resp = await request.beginRequest();
    final _usk =
        resp.data.responses.firstWhereOrNull((e) => e.nid == nid && e.usk?.isNotEmpty == true)?.usk ??
        resp.data.responses.firstWhereOrNull((e) => e.usk?.isNotEmpty == true)?.usk;
    if (_usk != null) {
      final oldUsk = usk;
      usk = CryptData.encryptMD5Usk(_usk);
      print('Update usk: $oldUsk->$usk($_usk)');
      final _encryptApi = resp.data.getResponseNull(nid)?.encryptApi;
      if (_encryptApi != null) encryptApi = _encryptApi;
    }
    resp.throwError(nid);
    return resp;
  }

  @override
  Future<FResponse> loginTop() async {
    network.agentData.raidRecords.clear();
    await _member();
    await _loginToMemberCenter();
    await Future.delayed(const Duration(seconds: 2));
    await _login();
    await Future.delayed(const Duration(seconds: 5));
    return _acPhp(
      key: 'toplogin',
      nid: 'login',
      params2: {"nickname": user.nickname, "sgtype": sgtype, "sgtag": sgtag},
    );
  }

  @override
  Future<FResponse> gamedataTop({bool checkAppUpdate = true}) async {
    final resp = await Dio().get(
      'https://static.biligame.com/config/fgo.config.js',
      options: Options(responseType: ResponseType.plain),
    );
    final m = RegExp(r"FateGO_(\d+\.\d+\.\d+)_").firstMatch(resp.data as String)!;
    final newVersion = m.group(1)!;
    if (AppVersion.compare(newVersion, network.gameTop.appVer) > 0) {
      network.gameTop.appVer = newVersion;
    }
    return _member();
  }

  @override
  Future<FResponse> homeTop() {
    return _acPhp(key: 'home', nid: 'home');
  }

  @override
  Future<FResponse> followerList({
    required int32_t questId,
    required int32_t questPhase,
    required bool isEnfoceRefresh,
  }) async {
    return _acPhp(
      key: 'followerlist',
      nid: 'follower_list',
      params3: {"questId": questId, "questPhase": questPhase, "refresh": isEnfoceRefresh ? 1 : 0},
    );
  }

  @override
  Future<FResponse> friendTop() {
    return _acPhp(key: 'friendtop', nid: 'friend_top');
  }

  @override
  Future<FResponse> friendOffer({required int64_t targetUserId}) {
    return _acPhp(key: 'friendoffer', nid: 'friend_offer', params3: {"targetUserId": targetUserId});
  }

  @override
  Future<FResponse> itemRecover({required int32_t recoverId, required int32_t num}) async {
    return _acPhp(key: 'itemrecover', nid: 'item_recover', params4: {"recoverId": recoverId, "num": num});
  }

  @override
  Future<FResponse> shopPurchase({required int32_t id, required int32_t num, int32_t anotherPayFlag = 0}) async {
    return _acPhp(
      key: 'shoppurchase',
      nid: 'purchase',
      params4: {"id": id, "num": num, if (anotherPayFlag > 0) "anotherPayFlag": anotherPayFlag},
    );
  }

  @override
  Future<FResponse> shopPurchaseByStone({required int32_t id, required int32_t num}) async {
    return _acPhp(key: 'shoppurchasebystone', nid: 'purchase_by_stone', params4: {"id": id, "num": num});
  }

  @override
  Future<FResponse> eventMissionClearReward({required List<int32_t> missionIds}) {
    return _acPhp(
      key: 'eventmissionreceive',
      nid: 'event_mission_receive',
      params1: {'missionIds': jsonEncode(missionIds)},
    );
  }

  @override
  Future<FResponse> eventMissionRandomCancel({required int32_t missionId}) {
    return _acPhp(
      key: 'eventmissionrandomcancel',
      nid: 'event_mission_random_cancel',
      params1: {'missionId': missionId},
    );
  }

  @override
  Future<FResponse> eventTradeStart({
    required int32_t eventId,
    required int32_t tradeStoreIdx,
    required int32_t tradeGoodsId,
    required int32_t tradeGoodsNum,
    int32_t itemId = 0,
  }) {
    return _acPhp(
      key: 'eventtradestart',
      nid: 'event_trade_start',
      params4: {
        'eventId': eventId,
        'tradeStoreIdx': tradeStoreIdx,
        'tradeGoodsId': tradeGoodsId,
        'tradeGoodsNum': tradeGoodsNum,
        'reduceTimeItemId': itemId,
      },
    );
  }

  @override
  Future<FResponse> eventTradeReceive({
    required int32_t eventId,
    required List<int32_t> tradeStoreIdxs,
    required int32_t receiveNum,
    required int32_t cancelTradeFlag,
  }) {
    return _acPhp(
      key: 'eventtradereceive',
      nid: 'event_trade_receive',
      params2: {'tradeStoreIdxs': jsonEncode(tradeStoreIdxs)},
      params4: {'eventId': eventId, 'receiveNum': receiveNum, 'cancelTradeFlag': cancelTradeFlag},
    );
  }

  @override
  Future<FResponse> eventTreasureBoxDraw({required int32_t treasureBoxId, required int32_t drawNum}) {
    return _acPhp(
      key: 'treasureboxdraw',
      nid: 'treasure_box_draw',
      params2: {'treasureBoxId': treasureBoxId, 'num': drawNum},
    );
  }

  @override
  Future<FResponse> eventCreateRecipe({required int32_t recipeId, required int32_t createNum}) {
    return _acPhp(
      key: 'eventcreaterecipe',
      nid: 'event_create_recipe',
      params2: {'recipeId': recipeId, 'num': createNum},
    );
  }

  @override
  Future<FResponse> userPresentReceive({
    required List<int64_t> presentIds,
    required int32_t itemSelectIdx,
    required int32_t itemSelectNum,
  }) {
    return _acPhp(
      key: 'presentreceive',
      nid: 'present_receive',
      params2: {'presentIds': jsonEncode(presentIds)},
      params4: {'itemSelectIdx': itemSelectIdx, 'itemSelectNum': itemSelectNum},
    );
  }

  @override
  Future<FResponse> userPresentList() {
    return _acPhp(key: 'presentlist', nid: 'present_list');
  }

  @override
  Future<FResponse> userPresentHistory() {
    return _acPhp(key: 'presenthistory', nid: 'present_receive_history');
  }

  @override
  Future<FResponse> gachaDraw({
    required int32_t gachaId,
    required int32_t num,
    // required int32_t warId,
    int32_t ticketItemId = 0,
    int32_t shopIdIdx = 1,
    required int32_t gachaSubId,
    List<int32_t> storyAdjustIds = const [],
    String selectBonusListData = "",
  }) {
    return _acPhp(
      key: 'gachadraw',
      nid: 'gacha_draw',
      params2: {"storyAdjustIds": jsonEncode(storyAdjustIds), "selectBonusList": selectBonusListData},
      params4: {
        "gachaId": gachaId,
        "num": num,
        "ticketItemId": ticketItemId,
        "shopIdIndex": shopIdIdx,
        "gachaSubId": gachaSubId,
      },
    );
  }

  @override
  Future<FResponse> gachaHistory({required int32_t gachaId}) {
    return _acPhp(key: 'gachadrawhistory', nid: 'gacha_draw_history', params4: {"gachaId": gachaId});
  }

  @override
  Future<FResponse> boxGachaDraw({required int32_t gachaId, required int32_t num}) {
    return _acPhp(key: 'boxgachadraw', nid: 'box_gacha_draw', params4: {"boxGachaId": gachaId, "num": num});
  }

  @override
  Future<FResponse> boxGachaReset({required int32_t gachaId}) {
    return _acPhp(key: 'boxgachareset', nid: 'box_gacha_reset', params4: {"boxGachaId": gachaId});
  }

  @override
  Future<FResponse> sellServant({required List<int64_t> servantUserIds, required List<int64_t> commandCodeUserIds}) {
    List<Map<String, dynamic>> _useSvtHash(List<int> ids) => [
      for (final id in ids) {"id": id, "num": 1},
    ];
    return _acPhp(
      key: 'shopsellsvt',
      nid: 'sell_svt',
      params2: {
        "sellData": jsonEncode(_useSvtHash(servantUserIds)),
        "sellCommandCode": jsonEncode(_useSvtHash(commandCodeUserIds)),
      },
    );
  }

  @override
  Future<FResponse> cardFavorite({
    required int64_t targetUsrSvtId,
    required int32_t imageLimitCount,
    required int32_t dispLimitCount,
    required int32_t commandCardLimitCount,
    required int32_t iconLimitCount,
    required int32_t portraitLimitCount,
    required bool isFavorite,
    required bool isLock,
    required bool isChoice,
    required int32_t commonFlag,
    required int32_t battleVoice,
    required int32_t randomSettingOwn,
    required int32_t randomSettingSupport,
    required int32_t limitCountSupport,
    required bool isPush,
    required int imageLimitCount2,
    required int dispLimitCount2,
    required int commandCardLimitCount2,
    required int iconLimitCount2,
    required int portraitLimitCount2,
    required int randomSettingOwn2,
    required int randomSettingSupport2,
    required int limitCountSupport2,
    required int transformVal,
  }) {
    return _acPhp(
      key: 'cardfavorite',
      nid: 'card_favorite',
      params2: {"userSvtId": targetUsrSvtId},
      params4: {
        "imageLimitCount": imageLimitCount,
        "dispLimitCount": dispLimitCount,
        "commandCardLimitCount": commandCardLimitCount,
        "iconLimitCount": iconLimitCount,
        "portraitLimitCount": portraitLimitCount,
        "isFavorite": isFavorite.toInt(), // -1 if not TutorialFlag.Id.TUTORIAL_LABEL_FAVORITE2
        "isLock": isLock.toInt(),
        "isChoice": isChoice.toInt(),
        "svtCommonFlag": commonFlag,
        "battleVoice": battleVoice,
        "randomLimitCount": randomSettingOwn,
        "randomLimitCountSupport": randomSettingSupport,
        "limitCountSupport": limitCountSupport,
        "isPush": isPush.toInt(),
        // TODO_CN 20270401 Francesca
        // "imageLimitCount2": imageLimitCount2,
        // "dispLimitCount2": dispLimitCount2,
        // "commandCardLimitCount2": commandCardLimitCount2,
        // "iconLimitCount2": iconLimitCount2,
        // "portraitLimitCount2": portraitLimitCount2,
        // "randomLimitCount2": randomSettingOwn2,
        // "randomLimitCountSupport2": randomSettingSupport2,
        // "limitCountSupport2": limitCountSupport2,
        // "transformVal": transformVal,
      },
    );
  }

  @override
  Future<FResponse> cardStatusSync({
    required List<int64_t> changeUserSvtIds,
    required List<int64_t> revokeUserSvtIds,
    required bool isStorage,
    required bool isLock,
    required bool isChoice,
  }) {
    return _acPhp(
      key: 'cardstatussync',
      nid: 'card_statussync',
      params1: {
        if (changeUserSvtIds.isNotEmpty) "changeUserSvtIds": jsonEncode(changeUserSvtIds),
        if (revokeUserSvtIds.isNotEmpty) "revokeUserSvtIds": jsonEncode(revokeUserSvtIds),
      },
      params3: {if (isStorage) "isStorage": 1, if (isLock) "isLock": 1, if (isChoice) "isChoice": 1},
    );
  }

  @override
  Future<FResponse> servantCombine({
    required int64_t baseUserSvtId,
    required List<int64_t> materialSvtIds,
    required int32_t useQp,
    required int32_t getExp,
  }) {
    return _acPhp(
      key: 'cardcombine',
      nid: 'card_combine',
      params2: {"baseUserSvtId": baseUserSvtId, "materialUserSvtIds": jsonEncode(materialSvtIds)},
      params4: {"useQp": useQp, "getExp": getExp},
    );
  }

  @override
  Future<FResponse> servantLimitCombine({required int64_t baseUserSvtId}) {
    return _acPhp(key: 'cardcombinelimit', nid: 'card_limit', params2: {"baseUserSvtId": baseUserSvtId});
  }

  @override
  Future<FResponse> servantLevelExceed({required int64_t baseUserSvtId}) {
    return _acPhp(key: 'cardcombineexceed', nid: 'card_combine_exceed', params2: {"baseUserSvtId": baseUserSvtId});
  }

  @override
  Future<FResponse> servantFriendshipExceed({required int64_t baseUserSvtId}) {
    return _acPhp(
      key: 'cardfriendshipexeceed', // typo: execeed not exceed
      nid: 'card_friendship_exceed',
      params2: {"baseUserSvtId": baseUserSvtId},
    );
  }

  @override
  Future<FResponse> servantSkillCombine({
    required int64_t baseUsrSvtId,
    required int32_t selectSkillIndex,
    required int32_t selectSkillId,
  }) {
    return _acPhp(
      key: 'cardcombineskill',
      nid: 'card_combine_skill',
      params2: {"baseUserSvtId": baseUsrSvtId, "num": selectSkillIndex, "skillId": selectSkillId},
    );
  }

  @override
  Future<FResponse> appendSkillCombine({
    required int64_t baseUsrSvtId,
    required int32_t skillNum,
    required int32_t currentSkillLv,
  }) {
    return _acPhp(
      key: 'cardcombineappendpassiveskill',
      nid: 'card_combine_append_passive_skill',
      params2: {"baseUserSvtId": baseUsrSvtId},
      params4: {"skillNum": skillNum, "currentSkillLv": currentSkillLv},
    );
  }

  @override
  Future<FResponse> servantTreasureDeviceCombine({
    required int64_t baseUsrSvtId,
    required int32_t selectTdIndex,
    required int32_t selectTdId,
    required List<int64_t> materialSvtIds,
  }) {
    return _acPhp(
      key: 'cardcombinetd',
      nid: 'card_combine_td',
      params2: {
        "baseUserSvtId": baseUsrSvtId,
        "num": selectTdIndex,
        "treasureDeviceId": selectTdId,
        "materialUserSvtIds": jsonEncode(materialSvtIds),
      },
    );
  }

  @override
  Future<FResponse> storageTakein({required List<int64_t> userSvtIds}) {
    return _acPhp(key: 'storagetakein', nid: 'storage_takein', params1: {"userSvtIds": jsonEncode(userSvtIds)});
  }

  @override
  Future<FResponse> storageTakeout({required List<int64_t> userSvtIds}) {
    return _acPhp(key: 'storagetakeout', nid: 'storage_takeout', params1: {"userSvtIds": jsonEncode(userSvtIds)});
  }

  @override
  Future<FResponse> servantEquipCombine({required int64_t baseUserSvtId, required List<int64_t> materialSvtIds}) {
    return _acPhp(
      key: 'svtequipcombine',
      nid: 'svt_equip_combine',
      params2: {"baseUserSvtId": baseUserSvtId, "materialUserSvtIds": jsonEncode(materialSvtIds)},
    );
  }

  @override
  Future<FResponse> commandCodeUnlock({required int32_t servantId, required int32_t idx}) {
    return _acPhp(key: 'commandcodeunlock', nid: 'command_code_unlock', params4: {"svtId": servantId, "idx": idx});
  }

  @override
  Future<FResponse> userStatusFlagSet({required List<int32_t> onFlagNumbers, required List<int32_t> offFlagNumbers}) {
    return _acPhp(
      key: 'userstatusflagset',
      nid: 'user_status_flag_set',
      params2: {
        if (onFlagNumbers.isNotEmpty) "onFlagNumbers": onFlagNumbers,
        if (offFlagNumbers.isNotEmpty) "offFlagNumbers": offFlagNumbers,
      },
    );
  }

  @override
  Future<FResponse> classBoardReleaseSquare({required int32_t classBoardBaseId, required int32_t squareId}) {
    return _acPhp(
      key: 'classboardreleasesquare',
      nid: 'class_board_release_square',
      params4: {"classBoardBaseId": classBoardBaseId, "squareId": squareId},
    );
  }

  @override
  Future<FResponse> classBoardReleaseLock({required int32_t classBoardBaseId, required int32_t squareId}) {
    return _acPhp(
      key: 'classboardreleaselock',
      nid: 'class_board_release_lock',
      params4: {"classBoardBaseId": classBoardBaseId, "squareId": squareId},
    );
  }

  @override
  Future<FResponse> deckSetup({required int64_t activeDeckId, required UserDeckEntity userDeck}) {
    return _acPhp(
      key: 'decksetup',
      nid: 'deck_setup',
      params2: {
        "activeDeckId": activeDeckId,
        "userDeck": jsonEncode([userDeck]),
      },
    );
  }

  @override
  Future<FResponse> userFormationSetup({required int32_t deckNo, required int64_t userEquipId}) {
    return _acPhp(
      key: 'userformationset',
      nid: 'user_formation',
      params2: {"deckNo": deckNo},
      params4: {"userEquipId": userEquipId},
    );
  }

  @override
  Future<FResponse> eventDeckSetup({
    required UserEventDeckEntity? userEventDeck,
    required DeckServantEntity? deckInfo,
    required int32_t eventId,
    required int32_t questId,
    required int32_t phase,
    int32_t restartWave = 0,
    List<GrandSvtInfo> grandSvtInfos = const [],
  }) {
    final _deckInfo = userEventDeck?.deckInfo ?? deckInfo;
    if (_deckInfo == null) {
      throw SilentException('event deckInfo must not be null');
    }
    return _acPhp(
      key: 'eventdecksetup',
      nid: 'event_deck_setup',
      params1: {"deckInfo": jsonEncode(_deckInfo)},
      params3: {
        "restartWave": restartWave,
        "eventId": eventId,
        "questId": questId,
        "phase": phase,
        "grandSvtInfo": jsonEncode(grandSvtInfos),
      },
    );
  }

  @override
  Future<FResponse> deckEditName({required int64_t deckId, required String deckName}) {
    return _acPhp(key: 'deckeditName', nid: 'deck_edit_name', params2: {"deckId": deckId, "deckName": deckName});
  }

  @override
  Future<FResponse> battleSetupScenario({required int32_t questId, required int32_t questPhase}) {
    return _acPhp(
      key: 'battlesetupscenario',
      nid: 'battle_setup_scenario',
      params4: {"questId": questId, "questPhase": questPhase},
    );
  }

  @override
  Future<FResponse> battleScenario({
    required int32_t questId,
    required int32_t questPhase,
    required List<int32_t> routeSelect,
  }) {
    return _acPhp(
      key: 'battlescenario',
      nid: 'battle_scenario',
      params2: {"routeSelect": jsonEncode(routeSelect)},
      params4: {"questId": questId, "questPhase": questPhase},
    );
  }

  @override
  Future<FResponse> battleSetup({
    required int32_t questId,
    required int32_t questPhase,
    required int64_t activeDeckId,
    required int64_t followerId,
    required int32_t followerClassId,
    required int32_t followerGrandGraphId,
    int32_t itemId = 0,
    int32_t boostId = 0,
    int32_t enemySelect = 0,
    int32_t questSelect = 0,
    int64_t userEquipId = 0,
    required int32_t followerType,
    List<int> routeSelect = const [],
    int32_t followerRandomLimitCount = 0, //?
    String choiceRandomLimitCounts = "{}",
    int32_t followerSpoilerProtectionLimitCount = 4, //?
    int32_t followerDispLimitCount = 0,
    int32_t followerIconLimitCount = 0,
    int32_t followerPortraitLimitCount = 0,
    int32_t followerCommandCardLimitCount = 0,
    int32_t followerTransformRandomLimitCount = 0,
    String choiceTransformRandomLimitCounts = "{}",
    int32_t followerTransformSpoilerProtectionLimitCount = 0,
    int32_t followerTransformDispLimitCount = 0,
    int32_t followerTransformIconLimitCount = 0,
    int32_t followerTransformPortraitLimitCount = 0,
    int32_t followerTransformCommandCardLimitCount = 0,
    int32_t recommendSupportIdx = 0,
    required int32_t followerSupportDeckId,
    int32_t campaignItemId = 0,
    int32_t restartWave = 0,
    List<int32_t> useRewardAddItemIds = const [],
  }) {
    return _acPhp(
      key: 'battlesetup',
      nid: 'battle_setup',
      params1: {
        "activeDeckId": activeDeckId,
        "followerId": followerId,
        "userEquipId": userEquipId,
        "routeSelect": jsonEncode(routeSelect),
        "choiceRandomLimitCounts": choiceRandomLimitCounts,
      },
      params3: {
        "questId": questId,
        "questPhase": questPhase,
        "followerClassId": followerClassId,
        "followerGrandGraphId": followerGrandGraphId,
        "itemId": itemId,
        "boostId": boostId,
        "enemySelect": enemySelect,
        "questSelect": questSelect,
        "followerType": followerType,
        "followerRandomLimitCount": followerRandomLimitCount,
        "followerSpoilerProtectionLimitCount": followerSpoilerProtectionLimitCount,
        "followerSupportDeckId": followerSupportDeckId,
        // TODO_CN 20270417
        // "followerDispLimitCount": followerDispLimitCount,
        // "followerIconLimitCount": followerIconLimitCount,
        // "followerPortraitLimitCount": followerPortraitLimitCount,
        // "followerCommandCardLimitCount": followerCommandCardLimitCount,

        // TODO_CN 20270401 Francesca
        // "choiceTransformRandomLimitCounts": choiceTransformRandomLimitCounts,
        // "followerTransformRandomLimitCount": followerTransformRandomLimitCount,
        // "followerTransformSpoilerProtectionLimitCount": followerTransformSpoilerProtectionLimitCount,

        // TODO_CN 20270417
        // "followerTransformDispLimitCount": followerTransformDispLimitCount,
        // "followerTransformIconLimitCount": followerTransformIconLimitCount,
        // "followerTransformPortraitLimitCount": followerTransformPortraitLimitCount,
        // "followerTransformCommandCardLimitCount": followerTransformCommandCardLimitCount,
        "recommendSupportIdx": 0,
        "campaignItemId": campaignItemId,
        "restartWave": restartWave,
        "useRewardAddItemIds": jsonEncode(useRewardAddItemIds),
      },
    );
  }

  @override
  Future<FResponse> battleResume({
    required int64_t battleId,
    required int32_t questId,
    required int32_t questPhase,
    required List<int32_t> usedTurnList,
  }) {
    return _acPhp(
      key: 'battleresume',
      nid: 'battle_resume',
      params3: {"battleId": battleId, "questId": questId, "questPhase": questPhase, "usedTurnList": usedTurnList},
    );
  }

  @override
  Future<FResponse> battleResult({
    required int64_t battleId,
    required BattleResultType resultType, // 0-none,1-win,2-lose,3-retire
    required BattleWinResultType winResult, // 1 or 1
    String scores = "",
    required BattleDataActionList action,
    List<List<int>> voicePlayedArray = const [], // [[svtId, x],...]
    List<int> aliveUniqueIds = const [], // add this if retire/fail
    List<BattleRaidResult> raidResult = const [],
    List<BattleSuperBossResult> superBossResult = const [],
    int32_t elapsedTurn = 1,
    required List<int32_t> usedTurnArray, // win 001, retire 100
    int32_t recordType = 1,
    Map<String, Object> recordJson = const {"turnMaxDamage": 0, "knockdownNum": 0, "totalDamageToAliveEnemy": 0},
    List<Map<String, Object>> firstNpPlayList = const [],
    List<PlayerServantNoblePhantasmUsageDataEntity> playerServantNoblePhantasmUsageData =
        const [], // []/ [{"svtId":403500,"followerType":0,"seqId":403500,"addCount":3}]"
    Map<int, int> usedEquipSkillDict = const {},
    Map<int, int> svtCommonFlagDict = const {},
    List<int32_t> skillShiftUniqueIdArray = const [],
    List<int64_t> skillShiftNpcSvtIdArray = const [],
    List<int32_t> calledEnemyUniqueIdArray = const [],
    List<int32_t> routeSelectIdArray = const [],
    List<int32_t> dataLostUniqueIdArray = const [],
    List waveInfos = const [],
    required int32_t waveNum,
    Map<int32_t, int32_t> battleMissionValueDict = const {},
    Duration? sendDelay,
  }) {
    final _battleResult = resultType.value, _winResult = winResult.value;

    Map<String, dynamic> dictionary = {
      "battleId": battleId,
      "battleResult": _battleResult,
      "winResult": _winResult,
      "scores": scores,
      "action": action.getSaveData(),
      "raidResult": jsonEncode(raidResult),
      "superBossResult": jsonEncode(superBossResult),
      "elapsedTurn": elapsedTurn,
      "recordType": recordType,
      "recordValueJson": recordJson,
      "tdPlayed": jsonEncode(firstNpPlayList),
      "useTreasureDevices": jsonEncode(playerServantNoblePhantasmUsageData.map((e) => e.getSaveData()).toList()),
      "usedEquipSkillList": usedEquipSkillDict,
      "svtCommonFlagList": svtCommonFlagDict,
      "skillShiftUniqueIds": skillShiftUniqueIdArray,
      "skillShiftNpcSvtIds": skillShiftNpcSvtIdArray,
      "calledEnemyUniqueIds": calledEnemyUniqueIdArray,
      "routeSelect": routeSelectIdArray,
      "dataLostUniqueIds": dataLostUniqueIdArray,
      "aliveUniqueIds": aliveUniqueIds,
      // added after battleStatus set
      // "battleStatus": 3845526358,
      // "voicePlayedList": "[]",
      // "usedTurnList": [2, 0, 1],
    };

    int64_t num1 = 0;
    for (final result in raidResult) {
      num1 += result.getStatusLong();
    }
    int64_t num2 = 0;
    if (superBossResult.isNotEmpty) {
      throw ArgumentError.value(superBossResult, 'superBossResult', 'superBossResult is not supported');
    }
    for (final result in superBossResult) {
      num2 += result.getStatusLong();
    }
    int64_t num3 = 0;

    for (int num4 in aliveUniqueIds) {
      num3 += num4;
    }

    dictionary['battleStatus'] = getCrc32([
      ...BitConverter.getInt64(network.mstData.user!.userId + _battleResult),
      ...BitConverter.getInt64(num1 - 4231125),
      ...BitConverter.getInt64(num3 ~/ 2),
      ...BitConverter.getInt64(battleId - 2147483647),
      ...BitConverter.getInt64(num2 - 2469110),
    ]);
    dictionary['voicePlayedList'] = jsonEncode(voicePlayedArray);
    dictionary['usedTurnList'] = usedTurnArray;
    dictionary['waveInfo'] = "[]";

    dictionary['reachedWave'] = waveNum;

    List<int> battleMissionTargetIds = battleMissionValueDict.keys.toList();
    battleMissionTargetIds.sort();
    List<int> battleMissionTargetValues = [for (final x in battleMissionTargetIds) battleMissionValueDict[x]!];
    dictionary['battleMissionTargetIds'] = battleMissionTargetIds;
    dictionary['battleMissionTargetValues'] = battleMissionTargetValues;

    logger.t('battle_result.result=${jsonEncode(dictionary)}');

    return _acPhp(
      key: 'battleresult',
      nid: 'battle_result',
      params2: {
        "raidResult": jsonEncode(raidResult),
        "superBossResult": jsonEncode(superBossResult),
        "result": jsonEncode(dictionary),
      },
      sendDelay: sendDelay,
    );
  }

  @override
  Future<FResponse> battleTurn({required int64_t battleId}) {
    return _acPhp(key: 'battleturn', nid: 'battle_turn', params2: {"battleId": battleId});
  }
}
