import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vitacare_shared/vitacare_shared.dart';

import 'package:nursenow_app/caregiver/core/caregiver_messages/caregiver_messages_repository.dart';
import 'package:nursenow_app/caregiver/core/inbox/inbox_repository.dart';
import 'package:nursenow_app/caregiver/core/providers.dart';
import 'package:nursenow_app/caregiver/core/storage/local_storage.dart';
import 'package:nursenow_app/patient_hospital/core/providers.dart' as host;
import 'package:nursenow_app/patient_hospital/core/storage/local_storage.dart' as host_storage;
import 'package:nursenow_app/caregiver/features/jobs/data/jobs_repository.dart';
import 'package:nursenow_app/caregiver/features/jobs/screens/jobs_screen.dart';
import 'package:nursenow_app/caregiver/features/jobs/screens/my_assignment_screen.dart';
import 'package:nursenow_app/caregiver/features/organisation_openings/data/organisation_openings_repository.dart';
import 'package:nursenow_app/caregiver/features/profile/data/profile_repository.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

JobModel _job(int number,
        {Map<String, dynamic>? application, String status = 'active', String postedAt = '2026-09-01T10:00:00Z'}) => JobModel.fromJson({
      'id': 'job-$number',
      'patient_job_number': number,
      'city': 'bangalore',
      'area': 'Indiranagar',
      'duty_type': 'day_duty',
      'frequency_of_care': 'daily',
      'care_duration': 'few_weeks',
      'start_date': '2026-09-01',
      'languages': ['hindi'],
      'salary_amount': '1800',
      'status': status,
      'posted_by': 'p1',
      'posted_at': postedAt,
      'created_at': '2026-08-01T10:00:00Z',
      if (application != null) 'my_application': application,
    });

Map<String, dynamic> _app(
  String status, {
  String? appliedAt = '2026-08-02T10:00:00Z',
  String? rejectedAt,
  String? acceptedAt,
  String? completedAt,
  bool byAdmin = false,
}) =>
    {
      'status': status,
      'applied_at': appliedAt,
      'rejected_at': rejectedAt,
      'accepted_at': acceptedAt,
      'completed_at': completedAt,
      'decided_by_admin': byAdmin,
    };

class _Jobs extends JobsRepository {
  final List<JobModel> active;
  final List<JobModel> history;
  _Jobs({required this.active, required this.history}) : super(Dio());
  @override
  Future<List<JobModel>> listActiveJobs() async => active;
  @override
  Future<List<JobModel>> getAssignedJobs() async => const [];
  @override
  Future<List<JobModel>> getJobHistory() async => history;
}

class _Openings extends OrganisationOpeningsRepository {
  _Openings() : super(Dio());
  @override
  Future<List<OrganisationRequirementModel>> listActive() async => const [];
  @override
  Future<List<OrganisationRequirementModel>> getAssigned() async => const [];
  @override
  Future<List<OrganisationRequirementModel>> getHistory() async => const [];
}

class _Messages extends CaregiverMessagesRepository {
  _Messages() : super(Dio());
  @override
  Future<List<CaregiverMessageModel>> get() async => const [];
}

class _Inbox extends InboxRepository {
  _Inbox() : super(Dio());
  @override
  Future<List<UserNotificationModel>> list() async => const [];
}

class _Profile extends ProfileRepository {
  _Profile() : super(Dio());
}

Future<void> _pump(WidgetTester tester, Widget screen, _Jobs jobs) async {
  await tester.binding.setSurfaceSize(const Size(400, 3000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({});
  final localStorage = await LocalStorage.create();
  final hostStorage = await host_storage.LocalStorage.create();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      localStorageProvider.overrideWithValue(localStorage),
      host.localStorageProvider.overrideWithValue(hostStorage),
      jobsRepositoryProvider.overrideWithValue(jobs),
      organisationOpeningsRepositoryProvider.overrideWithValue(_Openings()),
      caregiverMessagesRepositoryProvider.overrideWithValue(_Messages()),
      inboxRepositoryProvider.overrideWithValue(_Inbox()),
      profileRepositoryProvider.overrideWithValue(_Profile()),
    ],
    child: MaterialApp(home: screen),
  ));
  await _settle(tester);
  await _settle(tester);
}

void main() {
  // Posted Sep 1 (live again) unless stated. Her last actions are all in August.
  final rejectedLiveAgain =
      _job(601, application: _app('rejected', rejectedAt: '2026-08-03T10:00:00Z', byAdmin: true)); // reposted since
  final closedDuty = _job(602, application: _app('completed', acceptedAt: '2026-08-03T10:00:00Z', completedAt: '2026-08-20T10:00:00Z'));
  final notInterestedLiveAgain =
      _job(603, application: _app('rejected', appliedAt: null, rejectedAt: '2026-08-05T10:00:00Z')); // reposted since
  final notInterestedStillLive = _job(605,
      postedAt: '2026-08-01T10:00:00Z',
      application: _app('rejected', appliedAt: null, rejectedAt: '2026-08-05T10:00:00Z')); // never went away
  final rejectedStillLive = _job(606,
      postedAt: '2026-08-01T10:00:00Z',
      application: _app('rejected', rejectedAt: '2026-08-03T10:00:00Z', byAdmin: true)); // never went away
  final rejectedClosed = _job(604,
      status: 'closed', application: _app('rejected', rejectedAt: '2026-08-03T10:00:00Z', byAdmin: true));

  testWidgets('Find Jobs lists a job that is live AGAIN (declined, rejected or closed duty before), nothing that simply stayed live',
      (tester) async {
    await _pump(
      tester,
      const JobsScreen(),
      _Jobs(
        active: [rejectedLiveAgain, closedDuty, notInterestedLiveAgain, notInterestedStillLive, rejectedStillLive],
        history: const [],
      ),
    );
    expect(find.textContaining('PAT-JOB-601'), findsOneWidget);
    expect(find.textContaining('PAT-JOB-602'), findsOneWidget);
    expect(find.textContaining('PAT-JOB-603'), findsOneWidget);
    expect(find.textContaining('PAT-JOB-605'), findsNothing);
    expect(find.textContaining('PAT-JOB-606'), findsNothing);
    expect(find.text('3 open jobs you can apply to'), findsOneWidget);
  });

  testWidgets('the Past tab holds what is not live again (declined and still live, or closed) and not what is', (tester) async {
    await _pump(
      tester,
      const MyAssignmentScreen(),
      _Jobs(
        active: [rejectedLiveAgain, closedDuty, notInterestedLiveAgain, notInterestedStillLive, rejectedStillLive],
        history: [rejectedLiveAgain, closedDuty, notInterestedLiveAgain, notInterestedStillLive, rejectedStillLive, rejectedClosed],
      ),
    );
    await tester.tap(find.text('Past'));
    await _settle(tester);
    expect(find.textContaining('PAT-JOB-601'), findsNothing);
    expect(find.textContaining('PAT-JOB-602'), findsNothing);
    expect(find.textContaining('PAT-JOB-603'), findsNothing);
    expect(find.textContaining('PAT-JOB-605'), findsOneWidget);
    expect(find.textContaining('PAT-JOB-606'), findsOneWidget);
    expect(find.textContaining('PAT-JOB-604'), findsOneWidget);
  });
}
