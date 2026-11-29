import 'package:flutter_test/flutter_test.dart';

import 'package:chaldea/models/models.dart';

void main() {
  group('DataVals param helpers', () {
    test('hasParam only checks key presence', () {
      final vals = DataVals({'ForceAddState': 0});
      expect(vals.hasParam('ForceAddState'), isTrue);
      expect(vals.hasParam('ProcPassive'), isFalse);
    });

    test('getParam falls back only when the key is absent', () {
      final vals = DataVals({'Rate': 0, 'Value': 1200});
      expect(vals.getParam('Rate'), 0);
      expect(vals.getParam('Value'), 1200);
      expect(vals.getParam('Turn'), 0);
      expect(vals.getParam('Turn', -1), -1);
    });

    test('getParamBool treats a present key with 0 as false', () {
      final vals = DataVals({'CheckDuplicate': 0, 'ShowCardOnly': 2});
      expect(vals.getParamBool('CheckDuplicate'), isFalse);
      expect(vals.getParamBool('ShowCardOnly'), isTrue);
      expect(vals.getParamBool('BehaveAsFamilyBuff'), isFalse);
      expect(vals.getParamBool('BehaveAsFamilyBuff', true), isTrue);
    });

    test('getValsList keeps negatives, getParamArray drops non-positive', () {
      final vals = DataVals({
        'TargetList': [1, 2],
        'DamageRates': '300/600',
        'StartingPosition': 3,
        'BackStepTargets': 0,
        'TargetIndiv': -5,
        'HpReduceToRegainIndiv': 7,
      });
      expect(vals.getValsList('TargetList'), [1, 2]);
      expect(vals.getValsList('DamageRates'), [300, 600]);
      expect(vals.getValsList('StartingPosition'), [3]);
      expect(vals.getValsList('BackStepTargets'), isNull);
      expect(vals.getValsList('FieldIndividuality'), isNull);
      expect(vals.getValsList('TargetIndiv'), [-5], reason: 'negative individuality ids are valid');
      expect(vals.getParamArray('TargetIndiv'), isNull, reason: 'GetParamArray drops non-positive');
      expect(vals.getParamArray('HpReduceToRegainIndiv'), [7]);
    });
  });

  group('DataVals.isSatisfySupportSvt', () {
    test('absent key applies to both sides', () {
      final vals = DataVals({});
      expect(vals.isSatisfySupportSvt(true), isTrue);
      expect(vals.isSatisfySupportSvt(false), isTrue);
    });

    test('value 1 means support only', () {
      final vals = DataVals({'ApplySupportSvt': 1});
      expect(vals.isSatisfySupportSvt(true), isTrue);
      expect(vals.isSatisfySupportSvt(false), isFalse);
    });

    test('value 0 means non-support only', () {
      final vals = DataVals({'ApplySupportSvt': 0});
      expect(vals.isSatisfySupportSvt(true), isFalse);
      expect(vals.isSatisfySupportSvt(false), isTrue);
    });
  });
}
