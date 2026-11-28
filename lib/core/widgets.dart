import 'package:flutter/material.dart';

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

class PageBody extends StatelessWidget {
  const PageBody(this.children, {super.key, this.footer});
  final List<Widget> children;
  final Widget? footer;
  @override
  Widget build(BuildContext context) => Scaffold(
      bottomNavigationBar: footer,
      body: SafeArea(
          child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
            const BrandHeader(),
            const SizedBox(height: 32),
            ...children
          ])));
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
