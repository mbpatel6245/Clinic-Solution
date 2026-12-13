import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design/app_theme.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/views/home/appointment/tab_appointments.dart';
import '../../../ui/widgets/app_design.dart';
import '../data/public_clinic_repository.dart';

String publicText(BuildContext context, String key) =>
    context.tr('public', key);

String publicDays(BuildContext context, List<int> days) {
  const keys = [
    'dayMon',
    'dayTue',
    'dayWed',
    'dayThu',
    'dayFri',
    'daySat',
    'daySun',
  ];
  return [
    for (final d in days..sort())
      if (d >= 1 && d <= 7) publicText(context, keys[d - 1]),
  ].join(', ');
}

class _PublicFrame extends StatelessWidget {
  const _PublicFrame({required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: [
        TextButton(
          onPressed: () => context.go('/find'),
          child: Text(publicText(context, 'findClinic')),
        ),
        TextButton(
          onPressed: () => context.go('/login'),
          child: Text(publicText(context, 'signIn')),
        ),
      ],
    ),
    body: SafeArea(child: child),
  );
}

/// Public directory of published clinics, searchable by clinic, city,
/// doctor or specialty.
class FindClinicScreen extends StatefulWidget {
  const FindClinicScreen({super.key, this.repository});
  final PublicClinicRepository? repository;
  @override
  State<FindClinicScreen> createState() => _FindClinicScreenState();
}

class _FindClinicScreenState extends State<FindClinicScreen> {
  late final _clinics = (widget.repository ?? PublicClinicRepository())
      .published();
  String _query = '';

  @override
  Widget build(BuildContext context) => _PublicFrame(
    title: publicText(context, 'findClinicTitle'),
    child: AppPage(
      maxWidth: 960,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              labelText: publicText(context, 'searchHint'),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: AppSpacing.md),
          StreamBuilder<List<PublicClinic>>(
            stream: _clinics,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text(publicText(context, 'loadError'));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final items = snapshot.data!
                  .where((c) => c.matches(_query))
                  .toList();
              if (items.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Text(
                    publicText(context, 'noClinicsFound'),
                    textAlign: TextAlign.center,
                  ),
                );
              }
              return Column(
                children: [
                  for (final c in items)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.local_hospital_outlined),
                        title: Text(c.name),
                        subtitle: Text(
                          [
                            if (c.city.isNotEmpty) c.city,
                            if (c.specialties.isNotEmpty)
                              c.specialties.join(', '),
                            '${c.doctors.length} ${publicText(context, 'doctorsCount')}',
                          ].join(' · '),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.go('/c/${c.code}'),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    ),
  );
}

/// One clinic's public page with its doctors, hours and online booking.
class PublicClinicScreen extends StatefulWidget {
  const PublicClinicScreen({super.key, required this.code, this.repository});
  final String code;
  final PublicClinicRepository? repository;
  @override
  State<PublicClinicScreen> createState() => _PublicClinicScreenState();
}

class _PublicClinicScreenState extends State<PublicClinicScreen> {
  late final _clinic = (widget.repository ?? PublicClinicRepository()).byCode(
    widget.code,
  );
  bool _booked = false;

  @override
  Widget build(BuildContext context) => StreamBuilder<PublicClinic?>(
    stream: _clinic,
    builder: (context, snapshot) {
      final clinic = snapshot.data;
      return _PublicFrame(
        title: clinic?.name ?? publicText(context, 'clinicPage'),
        child: snapshot.hasError
            ? Center(child: Text(publicText(context, 'loadError')))
            : !snapshot.hasData &&
                  snapshot.connectionState != ConnectionState.active
            ? const Center(child: CircularProgressIndicator())
            : clinic == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Text(
                    publicText(context, 'clinicNotFound'),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : AppPage(
                maxWidth: 960,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      clinic.name,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    if (clinic.city.isNotEmpty || clinic.address.isNotEmpty)
                      Text(
                        [
                          clinic.address,
                          clinic.city,
                        ].where((v) => v.isNotEmpty).join(', '),
                      ),
                    if (clinic.about.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.md),
                      Text(clinic.about),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    AppSection(
                      title: publicText(context, 'hours'),
                      child: Text(
                        '${publicDays(context, [...clinic.workingDays])}\n'
                        '${clinic.openingTime}–${clinic.closingTime}'
                        '${clinic.phone.isEmpty ? '' : '\n${publicText(context, 'phone')}: ${clinic.phone}'}',
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    AppSection(
                      title: publicText(context, 'doctors'),
                      child: Column(
                        children: [
                          for (final d in clinic.doctors)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(
                                Icons.medical_services_outlined,
                              ),
                              title: Text(d.name),
                              subtitle: Text(
                                [
                                  d.specialty,
                                  d.qualifications,
                                ].where((v) => v.isNotEmpty).join(' · '),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (clinic.acceptingBookings)
                      FilledButton.icon(
                        onPressed: () async {
                          final saved = await showPublicBookingForm(
                            context,
                            clinicId: clinic.id,
                            doctors: clinic.doctors,
                          );
                          if (saved == true && mounted) {
                            setState(() => _booked = true);
                          }
                        },
                        icon: const Icon(Icons.event_available_outlined),
                        label: Text(publicText(context, 'requestAppointment')),
                      )
                    else
                      Text(publicText(context, 'notTakingBookings')),
                    if (_booked)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.md),
                        child: Text(publicText(context, 'bookingReceived')),
                      ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      publicText(context, 'publicPrivacyNote'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
      );
    },
  );
}
