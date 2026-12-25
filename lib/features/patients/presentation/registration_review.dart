import 'package:flutter/material.dart';
import '../../../core/design/app_theme.dart';
import '../../../shared/presentation/guarded_dialog_content.dart';
import '../../../core/design/revamp_labels.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../ui/widgets/app_design.dart';
import '../domain/patient_directory.dart';
import 'patient_labels.dart';
import 'patient_picker.dart';

class RegistrationReview extends StatefulWidget {
  const RegistrationReview({
    super.key,
    required this.patient,
    required this.patients,
    this.authorizationChanges,
    this.isAuthorized,
  });
  final PatientModel patient;
  final Stream<List<PatientModel>> patients;
  final Listenable? authorizationChanges;
  final bool Function()? isAuthorized;
  @override
  State<RegistrationReview> createState() => _RegistrationReviewState();
}

class _RegistrationReviewState extends State<RegistrationReview> {
  bool _reviewed = false, _separate = false, _care = false;
  @override
  Widget build(BuildContext context) {
    final l = PatientLabels.of(context), p = widget.patient;
    return GuardedDialogContent(
      message: l('scopeChanged'),
      changes: widget.authorizationChanges,
      isAuthorized: widget.isAuthorized,
      child: Theme(
        data: Theme.of(context),
        child: Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: StreamBuilder<List<PatientModel>>(
                stream: widget.patients,
                builder: (context, snapshot) {
                  final matches = registrationCandidates(
                    p,
                    snapshot.data ?? [],
                  );
                  final checked = snapshot.hasData && !snapshot.hasError;
                  // Nothing to compare when nobody similar is registered.
                  final compared = matches.isEmpty || (_reviewed && _separate);
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppHeading(
                        level: 1,
                        child: Text(
                          l('review'),
                          style: const TextStyle(
                            fontSize: AppFontSize.headline,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(l('reviewHint')),
                      const SizedBox(height: 24),
                      AppSection(
                        title: p.fullName,
                        child: Wrap(
                          spacing: 32,
                          runSpacing: 12,
                          children: [
                            for (final detail in [
                              p.phone,
                              p.email ?? '',
                              if (p.gender.isNotEmpty)
                                RevampLabels.of(context).text(p.gender),
                              patientAge(context, p),
                              if (p.allergies.isNotEmpty)
                                '${RevampLabels.of(context).text('allergies')}: ${p.allergies.map((a) => a == 'None known' ? RevampLabels.of(context).text('noneKnown') : a).join(', ')}',
                            ].where((v) => v.isNotEmpty))
                              Text(detail),
                            Text(p.address),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      AppSection(
                        title: l(
                          matches.isEmpty ? 'duplicateCheck' : 'possibleMatch',
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (matches.isNotEmpty) ...[
                              Text(l('matchHint')),
                              const SizedBox(height: 12),
                            ],
                            if (snapshot.hasError)
                              Text(l('loadError'))
                            else if (!snapshot.hasData)
                              const AppLoadingBar()
                            else if (matches.isEmpty)
                              Text(l('none'))
                            else
                              for (final match in matches)
                                ListTile(
                                  title: Text(match.fullName),
                                  subtitle: Text(
                                    patientSummary(context, match),
                                  ),
                                ),
                            if (matches.isNotEmpty)
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                value: _reviewed,
                                onChanged: (v) =>
                                    setState(() => _reviewed = v ?? false),
                                title: Text(l('reviewed')),
                              ),
                            if (matches.isNotEmpty)
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                value: _separate,
                                onChanged: (v) =>
                                    setState(() => _separate = v ?? false),
                                title: Text(l('separate')),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      AppSection(
                        title: l('consent'),
                        child: Column(
                          children: [
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              value: _care,
                              onChanged: (v) =>
                                  setState(() => _care = v ?? false),
                              title: Text(l('careConsent')),
                            ),
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(l('reminder')),
                              subtitle: Text(
                                l(
                                  p.notificationConsent == true
                                      ? 'yes'
                                      : 'noMessages',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      if (checked && !(compared && _care)) ...[
                        Text(
                          l(compared ? 'needConsent' : 'needCompare'),
                          textAlign: TextAlign.end,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                      ],
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          OutlinedButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: Text(l('edit')),
                          ),
                          FilledButton(
                            onPressed: checked && compared && _care
                                ? () => Navigator.pop(context, true)
                                : null,
                            child: Text(l('confirm')),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
