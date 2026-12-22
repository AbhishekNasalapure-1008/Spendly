// FACULTY EXPLANATION:
// "I reuse these widgets to keep the header, loading screen and cards consistent across
// pages."
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

const green = Color(0xff187a54);
const ink = Color(0xff10251d);
const muted = Color(0xff76857d);

// This stateless widget draws the compact logo using its supplied configuration.
class BrandHeader extends StatelessWidget {
  const BrandHeader({super.key});
  // Align the bundled header image within the space provided by the parent.
  @override
  Widget build(BuildContext context) => Align(
      alignment: Alignment.centerLeft,
      child: Image.asset('assets/brand/header.png',
          width: 116, semanticLabel: 'Spendly'));
}

// Show the full brand while the first screen waits for data.
class BrandLoading extends StatelessWidget {
  const BrandLoading({super.key});
  // Place the logo and progress indicator together on a loading page.
  @override
  Widget build(BuildContext context) => Scaffold(
          body: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
        Image.asset('assets/brand/spendly.png',
            width: 164, semanticLabel: 'Spendly'),
        const SizedBox(height: 24),
        const CircularProgressIndicator(semanticsLabel: 'Loading'),
      ])));
}

// Return to the previous screen when possible, otherwise open the supplied fallback route.
void backTo(BuildContext context, String fallback) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(fallback);
  }
}

// The shared app bar keeps branding and navigation visible above scrolling content.
class SpendlyAppBar extends StatelessWidget implements PreferredSizeWidget {
  const SpendlyAppBar({super.key, this.backFallback, this.showProfile = true});

  final String? backFallback;
  final bool showProfile;

  // Tell Scaffold how much vertical space to reserve for the header.
  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  // Build the header using the optional back destination and profile shortcut.
  @override
  Widget build(BuildContext context) => AppBar(
        automaticallyImplyLeading: false,
        leading: backFallback == null
            ? null
            : BackButton(onPressed: () => backTo(context, backFallback!)),
        titleSpacing: backFallback == null ? 20 : 0,
        title: const BrandHeader(),
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        scrolledUnderElevation: 0,
        actions: [
          if (showProfile)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: IconButton(
                tooltip: 'Open Profile & Settings',
                onPressed: () => context.push('/profile'),
                icon: const CircleAvatar(
                  radius: 17,
                  backgroundColor: ink,
                  child: Icon(Icons.person_outline, size: 21, color: Colors.white),
                ),
              ),
            ),
        ],
      );
}

// This page wrapper gives screens a common app bar, content region and optional footer.
class PageBody extends StatelessWidget {
  const PageBody(this.children, {super.key, this.footer, this.appBar = const SpendlyAppBar()});
  final List<Widget> children;
  final Widget? footer;
  final SpendlyAppBar appBar;

  // Put the page content in the scrolling area while the header and footer stay in place.
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: appBar,
      bottomNavigationBar: footer,
      body: SafeArea(
          top: false,
          child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: children)));
}

// A summary card pairs a title with a value or short explanation.
class InfoCard extends StatelessWidget {
  const InfoCard(this.title, this.detail, {super.key, this.dark = false});
  final String title, detail;
  final bool dark;
  // Apply the chosen light or dark styling to the two pieces of text.
  @override
  Widget build(BuildContext context) => Container(
      margin: const EdgeInsets.only(bottom: 13),
      decoration: BoxDecoration(
          color: dark ? ink : Colors.white,
          borderRadius: BorderRadius.circular(16)),
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 16,
                color: dark ? Colors.white : ink)),
        const SizedBox(height: 10),
        Text(detail, style: TextStyle(color: dark ? Colors.white : muted))
      ]));
}

// A heading groups a page title with its supporting caption.
class Heading extends StatelessWidget {
  const Heading(this.title, this.caption, {super.key});
  final String title, caption;
  // Stack the supplied title and caption vertically like a CSS column.
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w600)),
        Text(caption, style: const TextStyle(color: muted)),
        const SizedBox(height: 24)
      ]);
}
