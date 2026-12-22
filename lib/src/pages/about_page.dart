import 'dart:core';

import 'package:flutter/material.dart';
import 'package:lolisnatcher/src/utils/content_policy.dart';

import 'package:url_launcher/url_launcher_string.dart';

import 'package:lolisnatcher/src/data/constants.dart';
import 'package:lolisnatcher/src/handlers/settings_handler.dart';
import 'package:lolisnatcher/src/pages/settings/language_page.dart';
import 'package:lolisnatcher/src/widgets/common/settings_widgets.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: SettingsAppBar(title: context.loc.appName),
      body: Center(
        child: ListView(
          children: [
            Container(
              margin: const EdgeInsets.fromLTRB(10, 10, 10, 10),
              child: const Text(Constants.forkNotice, style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            SettingsButton(
              name: 'Report a problem with this fork',
              icon: const Icon(Icons.bug_report_outlined),
              trailingIcon: const Icon(Icons.exit_to_app),
              action: () {
                launchUrlString(
                  Constants.forkIssuesURL,
                  mode: LaunchMode.externalApplication,
                );
              },
            ),
            SettingsButton(
              name: 'This fork on GitHub',
              icon: const Icon(Icons.public),
              trailingIcon: const Icon(Icons.exit_to_app),
              action: () {
                launchUrlString(
                  Constants.githubURL,
                  mode: LaunchMode.externalApplication,
                );
              },
            ),
            SettingsButton(
              name: 'Original LoliSnatcher on GitHub',
              icon: const Icon(Icons.public),
              trailingIcon: const Icon(Icons.exit_to_app),
              action: () {
                launchUrlString(
                  Constants.upstreamURL,
                  mode: LaunchMode.externalApplication,
                );
              },
            ),
            //
            if (!ContentPolicy.isFromStore) ...[
              const SizedBox(height: kMinInteractiveDimension),
              Container(
                margin: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                child: Text(context.loc.settings.about.logoArtistThanks),
              ),
              SettingsButton(
                name: 'Showers-U - Pixiv',
                icon: const Icon(Icons.public),
                trailingIcon: const Icon(Icons.exit_to_app),
                action: () {
                  launchUrlString(
                    'https://www.pixiv.net/en/users/28366691',
                    mode: LaunchMode.externalApplication,
                  );
                },
              ),
            ],
            //
            const SizedBox(height: kMinInteractiveDimension),
            Container(
              margin: const EdgeInsets.fromLTRB(10, 10, 10, 10),
              child: Text('${context.loc.settings.about.developers}:'),
            ),
            SettingsButton(
              name: 'NO-ob - Github',
              icon: const Icon(Icons.public),
              trailingIcon: const Icon(Icons.exit_to_app),
              action: () {
                launchUrlString(
                  'https://github.com/NO-ob',
                  mode: LaunchMode.externalApplication,
                );
              },
            ),
            SettingsButton(
              name: 'NANI-SORE - Github',
              icon: const Icon(Icons.public),
              trailingIcon: const Icon(Icons.exit_to_app),
              action: () {
                launchUrlString(
                  'https://github.com/NANI-SORE',
                  mode: LaunchMode.externalApplication,
                );
              },
            ),
            //
            const SizedBox(height: kMinInteractiveDimension),
            Container(
              margin: const EdgeInsets.fromLTRB(10, 10, 10, 10),
              child: Text('${context.loc.settings.about.localizers}:'),
            ),
            ...AppLocaleExt.allowedValues.map((l) {
              if (l.translators == null) {
                return const SizedBox.shrink();
              }

              return SettingsButton(
                name: l.englishName,
                subtitle: Text(l.translators!),
                icon: buildFlag(context, l),
              );
            }),
            //
            const SizedBox(height: kMinInteractiveDimension),
            Container(
              margin: const EdgeInsets.fromLTRB(10, 10, 10, 10),
              child: Text(context.loc.settings.about.releasesMsg),
            ),
            SettingsButton(
              name: context.loc.settings.about.releases,
              icon: const Icon(Icons.public),
              trailingIcon: const Icon(Icons.exit_to_app),
              action: () {
                launchUrlString(
                  '${Constants.githubURL}/releases',
                  mode: LaunchMode.externalApplication,
                );
              },
            ),
            SettingsButton(
              name: context.loc.settings.about.licenses,
              icon: const Icon(Icons.document_scanner),
              action: () {
                showLicensePage(
                  context: context,
                  applicationName: context.loc.appName,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
