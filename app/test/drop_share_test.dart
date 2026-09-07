import 'dart:io';

import 'package:drop_p2p/drop_p2p.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallery/services/drop_service.dart';
import 'package:gallery/widgets/drop_share.dart';

void main() {
  test('Gallery rejects file-kind offers and keeps media-only offers', () {
    expect(galleryShouldRejectOffer(['image', 'video']), isFalse);
    expect(galleryShouldRejectOffer(['image', 'file']), isTrue);
    expect(galleryShouldOwnListen(oneDropInstalled: true), isFalse);
    expect(galleryShouldOwnListen(oneDropInstalled: false), isTrue);
    final split = splitOfferIndexes(['image', 'file', 'video']);
    expect(split.media, [0, 2]);
    expect(split.files, [1]);
  });

  test('payload label prefers photos, then videos, then a mix', () {
    expect(dropPayloadLabel(photos: 1, videos: 0), '1 photo');
    expect(dropPayloadLabel(photos: 4, videos: 0), '4 photos');
    expect(dropPayloadLabel(photos: 0, videos: 1), '1 video');
    expect(dropPayloadLabel(photos: 2, videos: 3), '2 photos · 3 videos');
    expect(dropPayloadLabel(photos: 1, videos: 1), '1 photo · 1 video');
  });

  test('offer summary includes size', () {
    final offer = DropOffer(
      id: 'o',
      peerId: 'p',
      peerName: 'Kitchen',
      files: const [
        DropFileInfo(name: 'a.jpg', kind: 'image', size: 2 * 1024 * 1024),
        DropFileInfo(name: 'b.mp4', kind: 'video', size: 8 * 1024 * 1024),
      ],
      from: InternetAddress.loopbackIPv4,
    );
    expect(dropOfferSummary(offer), '1 photo · 1 video · 10 MB');
  });

  test('declined Drop names the other phone', () {
    expect(DropDeclined().toString(), 'They declined this One Drop');
  });

  test('receive progress is payload bytes, not file count', () {
    const files = [
      DropFileInfo(name: 'a.jpg', kind: 'image', size: 2 * 1024 * 1024),
      DropFileInfo(name: 'b.mp4', kind: 'video', size: 8 * 1024 * 1024),
    ];
    expect(dropOfferTotalBytes(files), 10 * 1024 * 1024);
    expect(dropOfferPriorBytes(files, 1), 2 * 1024 * 1024);
    const mid = DropReceiveProgress(
      offerId: 'o',
      peerName: 'Kitchen',
      receivedBytes: 5 * 1024 * 1024,
      totalBytes: 10 * 1024 * 1024,
      fileIndex: 1,
      fileCount: 2,
    );
    expect(mid.fraction, 0.5);
    expect(mid.percent, 50);
    const done = DropReceiveProgress(
      offerId: 'o',
      peerName: 'Kitchen',
      receivedBytes: 10 * 1024 * 1024,
      totalBytes: 10 * 1024 * 1024,
      fileIndex: 1,
      fileCount: 2,
      done: true,
    );
    expect(done.fraction, 1);
    expect(done.percent, 100);
  });

  testWidgets('receive ring paints payload percent in the hole', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: DropReceiveRing(fraction: 0.42)),
        ),
      ),
    );
    expect(find.text('42%'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
