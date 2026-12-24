import 'package:clinic_solution/features/public_site/data/public_clinic_repository.dart';
import 'package:clinic_solution/features/public_site/presentation/public_clinic_screens.dart';
import 'package:clinic_solution/ui/navigation/page_titles.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('public pages have their own indexable title and address', () {
    final privacy = pageMetaFor('/privacy');
    expect(privacy.title, 'Privacy policy | Uvilo');
    expect(privacy.canonicalPath, '/privacy');
    expect(privacy.indexable, isTrue);
    expect(isPublicContentPage('/about'), isTrue);
  });

  test('app screens are never indexable and have no canonical address', () {
    for (final path in ['/login', '/home', '/register', '/nowhere']) {
      final meta = pageMetaFor(path);
      expect(meta.indexable, isFalse, reason: path);
      expect(meta.canonicalPath, isNull, reason: path);
      expect(isPublicContentPage(path), isFalse, reason: path);
    }
  });

  test('clinic pages describe the clinic for search engines', () {
    const clinic = PublicClinic(
      id: 'x',
      code: 'maruti',
      name: 'Maruti Clinic',
      city: 'Surat',
      address: '12 Ring Road',
      phone: '+91 90000 00000',
      openingTime: '09:00',
      closingTime: '18:00',
      workingDays: [1, 2, 3],
      acceptingBookings: true,
      doctors: [
        PublicDoctor(
          id: 'd',
          name: 'Dr. Asha Patel',
          specialty: 'Paediatrics',
          qualifications: 'MD',
        ),
      ],
    );
    final meta = clinicPageMeta(clinic);
    expect(meta.title, 'Maruti Clinic, Surat | Book on Uvilo');
    expect(meta.canonicalPath, '/c/maruti');
    expect(pageMetaFor('/c/maruti/book').canonicalPath, '/c/maruti');
    expect(meta.description, contains('Dr. Asha Patel'));
    final data = meta.structuredData!;
    expect(data['@type'], 'MedicalClinic');
    expect(data['url'], 'https://uvilo.in/c/maruti');
    final hours = data['openingHoursSpecification'] as Map;
    expect(hours['dayOfWeek'], [
      'https://schema.org/Monday',
      'https://schema.org/Tuesday',
      'https://schema.org/Wednesday',
    ]);
    expect(data['potentialAction'], isNotNull);
  });
}
