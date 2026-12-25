import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/services/seasonal_logo_service.dart';

void main() {
  test('seasonal logo accepts only the three stored names', () {
    expect(SeasonalLogoAsset.parse('normal'), SeasonalLogo.normal);
    expect(SeasonalLogoAsset.parse('ramadan'), SeasonalLogo.ramadan);
    expect(SeasonalLogoAsset.parse('eid'), SeasonalLogo.eid);
    expect(SeasonalLogoAsset.parse('unknown'), isNull);
    expect(SeasonalLogoAsset.parse(null), isNull);
  });

  test('seasonal logo maps to bundled assets', () {
    expect(SeasonalLogo.normal.assetPath, 'assets/images/logo.jpg');
    expect(SeasonalLogo.ramadan.assetPath, 'assets/images/logo_ramadan.jpg');
    expect(SeasonalLogo.eid.assetPath, 'assets/images/logo_eid.jpg');
  });
}
