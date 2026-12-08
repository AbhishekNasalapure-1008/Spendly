import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

const green = Color(0xff187a54);
const ink = Color(0xff10251d);
const muted = Color(0xff76857d);

class BrandHeader extends StatelessWidget {
  const BrandHeader({super.key});
  @override
  Widget build(BuildContext context) => Align(
      alignment: Alignment.centerLeft,
      child: Image.asset('assets/brand/header.png',
          width: 116, semanticLabel: 'Spendly'));
}

class BrandLoading extends StatelessWidget {
  const BrandLoading({super.key});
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

void backTo(BuildContext context, String fallback) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(fallback);
  }
}

class SpendlyAppBar extends StatelessWidget implements PreferredSizeWidget {
  const SpendlyAppBar({super.key, this.backFallback, this.showProfile = true});

  final String? backFallback;
  final bool showProfile;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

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

class PageBody extends StatelessWidget {
  const PageBody(this.children, {super.key, this.footer, this.appBar = const SpendlyAppBar()});
  final List<Widget> children;
  final Widget? footer;
  final SpendlyAppBar appBar;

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

class InfoCard extends StatelessWidget {
  const InfoCard(this.title, this.detail, {super.key, this.dark = false});
  final String title, detail;
  final bool dark;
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

class Heading extends StatelessWidget {
  const Heading(this.title, this.caption, {super.key});
  final String title, caption;
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w600)),
        Text(caption, style: const TextStyle(color: muted)),
        const SizedBox(height: 24)
      ]);
}
