import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:image/image.dart' as img_util;
import 'package:material_ui/material_ui.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path/path.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:saver_gallery/saver_gallery.dart';
import 'package:uuid/uuid.dart';

import 'package:chaldea/app/modules/tools/chara_figure/custom_chara_figure.dart';
import 'package:chaldea/app/modules/tools/chara_figure/source.dart';
import 'package:chaldea/app/tools/icon_cache_manager.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/db.dart';
import 'package:chaldea/packages/platform/platform.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/image/image_viewer.dart';

import '../../app/app.dart';
import '../../packages/packages.dart';
import '../custom_dialogs.dart';

class ImageActions {
  static Future showSaveShare({
    required BuildContext? context,
    Uint8List? data,
    String? srcFp,
    String? url,
    bool gallery = true,
    String? destFp,
    bool share = true,
    String? shareText,
    String? defaultFilename,
    List<Widget> extraHeaders = const [],
    Future<void> Function()? onClearCache,
  }) {
    assert(srcFp != null || data != null);
    if (context == null) return Future.value();
    if (srcFp == null && data == null) return Future.value();
    img_util.Image? image;
    try {
      if (data != null) {
        image = img_util.decodeImage(data);
      }
    } catch (e) {
      //
    }
    final imageFormat = data == null ? null : img_util.findFormatForData(data);
    final imageMeta = [
      if (image != null) 'Size ${image.width}×${image.height}',
      if (imageFormat != null && imageFormat != img_util.ImageFormat.invalid) imageFormat.name.toUpperCase(),
      if (data != null) formatBytes(data.length),
    ].join(' · ');
    // Built-in sheet + DraggableScrollableSheet.
    //
    // The sheet-level drag gesture always loses the gesture arena to any
    // scrollable inside it, so a plain ListView can only ever scroll and the
    // sheet can never be dragged away. DraggableScrollableSheet is the widget
    // BottomSheet is built to coordinate with: BottomSheet listens to
    // DraggableScrollableNotification and closes itself once the extent reaches
    // minChildSize (see BottomSheet.extentChanged). That is what replaced
    // modal_bottom_sheet's ModalScrollController.
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        List<Widget> children = [
          ...extraHeaders,
          if (data != null && 1 > 2)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: 200),
              child: FittedBox(
                fit: .fitHeight,
                child: DecoratedBox(
                  decoration: BoxDecoration(border: .all(color: Colors.blue)),
                  child: Image.memory(data, fit: .fitHeight),
                ),
              ),
            ),
          if (imageMeta.isNotEmpty) ListTile(dense: true, title: Text(imageMeta)),
          if (url != null)
            ListTile(
              dense: true,
              title: Text(url, style: Theme.of(context).textTheme.bodySmall),
              onLongPress: () {
                copyToClipboard(url);
                EasyLoading.showToast(S.current.copied);
              },
              trailing: GestureDetector(
                onTap: () {
                  copyToClipboard(url);
                  EasyLoading.showToast(S.current.copied);
                },
                child: const Icon(Icons.copy, size: 18),
              ),
            ),
          if (data != null || srcFp != null)
            ListTile(
              leading: const Icon(Icons.preview),
              title: Text(S.current.preview),
              onTap: () {
                ImageProvider? provider;
                if (data != null) {
                  provider = MemoryImage(data);
                } else if (!kIsWeb && srcFp != null) {
                  provider = FileImage(File(srcFp));
                }
                if (provider == null) return;
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => FullscreenImageViewer(children: [Image(image: provider!)]),
                  ),
                );
              },
            ),
          if (PlatformU.supportCopyImage && (data != null || srcFp != null))
            ListTile(
              leading: const Icon(Icons.paste),
              title: Text(S.current.copy),
              onTap: () async {
                try {
                  // Navigator.pop(context);
                  Uint8List? _bytes = data;
                  _bytes ??= await FilePlus(srcFp!).readAsBytes();
                  await Pasteboard.writeImage(_bytes);
                  EasyLoading.showSuccess(S.current.copied);
                } catch (e, s) {
                  EasyLoading.showError(e.toString());
                  logger.e('copy image to clipboard failed', e, s);
                }
              },
            ),
          if (url != null && CharaFigureSource.tryParse(url) != null)
            ListTile(
              leading: const Icon(Icons.face_retouching_natural_outlined),
              title: Text(S.current.custom_chara_figure),
              onTap: () {
                router.pushPage(CustomCharaFigurePage(source: CharaFigureSource.tryParse(url)!));
              },
            ),
        ];
        if (kIsWeb && srcFp != null && !srcFp.startsWith(kStaticHostRoot)) {
          children.add(
            ListTile(
              leading: const Icon(Icons.download),
              title: Text(S.current.download),
              onTap: () async {
                if (await canLaunch(srcFp)) {
                  launch(srcFp);
                }
              },
            ),
          );
        }
        if (gallery && PlatformU.isMobile) {
          children.add(
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: Text(S.current.save_to_photos),
              onTap: () async {
                Navigator.pop(context);
                try {
                  // skipIfExists is false, so saving does not need photo read access.
                  Permission? permission;
                  if (PlatformU.isIOS) {
                    permission = Permission.photosAddOnly;
                  } else if (PlatformU.isAndroid && (await DeviceInfoPlugin().androidInfo).version.sdkInt < 29) {
                    permission = Permission.storage;
                  }
                  if (permission != null && !(await permission.request()).isGranted) {
                    EasyLoading.showError(S.current.failed);
                    return;
                  }

                  final fileName = basename(destFp ?? srcFp ?? const Uuid().v4());
                  final SaveResult result;
                  if (srcFp != null) {
                    result = await SaverGallery.saveFile(filePath: srcFp, fileName: fileName, skipIfExists: false);
                  } else if (data != null) {
                    result = await SaverGallery.saveImage(data, quality: 100, fileName: fileName, skipIfExists: false);
                  } else {
                    return;
                  }
                  if (result.isSuccess) {
                    EasyLoading.showSuccess(S.current.saved);
                  } else {
                    EasyLoading.showError(result.errorMessage ?? S.current.failed);
                  }
                } catch (e, s) {
                  EasyLoading.showError(e.toString());
                  logger.e('save image to gallery failed', e, s);
                }
              },
            ),
          );
        }
        if (!PlatformU.isWeb && destFp != null) {
          children.add(
            ListTile(
              leading: const Icon(Icons.save),
              title: Text(S.current.save),
              onTap: () {
                Navigator.pop(context);
                try {
                  final bytes = data ?? File(srcFp!).readAsBytesSync();
                  File(destFp).parent.createSync(recursive: true);
                  File(destFp).writeAsBytesSync(bytes);
                } catch (e, s) {
                  EasyLoading.showError(e.toString());
                  logger.e('save image to file failed', e, s);
                  return;
                }
                SimpleConfirmDialog(
                  showCancel: false,
                  title: Text(S.current.saved),
                  content: Text(db.paths.convertIosPath(destFp)),
                  actions: [
                    if (PlatformU.isDesktop)
                      TextButton(
                        onPressed: () {
                          openFile(dirname(destFp));
                        },
                        child: Text(S.current.open),
                      ),
                  ],
                ).showDialog(context);
              },
            ),
          );
        }
        if ((data != null || srcFp != null) && !kIsWeb) {
          children.add(
            ListTile(
              leading: const Icon(Icons.save),
              title: Text(S.current.save_as),
              onTap: () {
                String? filename = defaultFilename;
                if (filename == null) {
                  if (url != null) {
                    final urlfn = Uri.tryParse(url)?.pathSegments.lastOrNull;
                    if (urlfn != null && urlfn.isNotEmpty) {
                      filename = urlfn;
                    }
                  }
                  if (srcFp != null) {
                    filename ??= basename(srcFp);
                  }
                }
                if (filename == null) {
                  final now = DateTime.now();
                  final random = Random();

                  final datePart = [
                    now.year.toString().padLeft(4, '0'),
                    now.month.toString().padLeft(2, '0'),
                    now.day.toString().padLeft(2, '0'),
                  ].join('');

                  final timePart = [
                    now.hour.toString().padLeft(2, '0'),
                    now.minute.toString().padLeft(2, '0'),
                    now.second.toString().padLeft(2, '0'),
                  ].join('');

                  final msPart = now.millisecond.toString().padLeft(3, '0');

                  final hexChars = '0123456789abcdef';
                  final randPart = List.generate(6, (_) => hexChars[random.nextInt(16)]).join('');

                  filename = 'IMG_${datePart}_${timePart}_${msPart}_$randPart.png';
                }
                FilePickerU.saveFile(data: data ?? File(srcFp!).readAsBytesSync(), filename: filename);
              },
            ),
          );
        }
        if (kIsWeb && data != null) {
          children.add(
            ListTile(
              leading: const Icon(Icons.save),
              title: Text(S.current.save),
              onTap: () {
                Navigator.pop(context);
                kPlatformMethods.downloadFile(data, pathlib.basename(destFp ?? 'downloadimage.png'));
              },
            ),
          );
        }

        if (share && PlatformU.isMobile) {
          children.add(
            ListTile(
              leading: const Icon(Icons.share),
              title: Text(S.current.share),
              onTap: () async {
                Navigator.pop(context);
                if (srcFp != null) {
                  await ShareX.shareFile(srcFp, text: shareText, context: context);
                } else if (data != null) {
                  // Although, it may not be PNG
                  String fn = '${const Uuid().v5(Namespace.url.value, data.hashCode.toString())}.png';
                  String tmpFp = join(db.paths.tempDir, fn);
                  File(tmpFp)
                    ..createSync(recursive: true)
                    ..writeAsBytesSync(data);
                  await ShareX.shareFile(tmpFp, text: shareText, context: context);
                }
              },
            ),
          );
        }
        if (onClearCache != null) {
          children.add(
            ListTile(
              leading: const Icon(Icons.cached),
              title: Text(S.current.clear_cache),
              onTap: () {
                Navigator.pop(context);
                onClearCache();
              },
            ),
          );
        }
        children.addAll([
          Material(color: Colors.grey.withAlpha(26), child: const SizedBox(height: 6)),
          ListTile(
            leading: const Icon(Icons.close),
            title: Text(S.current.cancel),
            onTap: () {
              Navigator.pop(context);
            },
          ),
        ]);
        // No shrinkWrap: the scrollable must fill the sheet so that
        // DraggableScrollableSheet can hand the drag over once the list hits
        // its edge. maxChildSize < 1 keeps the barrier reachable, so the sheet
        // can always be dismissed even on a very short window.
        return DraggableScrollableSheet(
          initialChildSize: 0.5,
          minChildSize: 0.25,
          maxChildSize: 0.95,
          expand: false,
          builder: (context, scrollController) {
            return ListView.separated(
              controller: scrollController,
              itemBuilder: (context, index) => children[index],
              separatorBuilder: (_, _) => const Divider(height: 0.5, thickness: 0.5),
              itemCount: children.length,
            );
          },
        );
      },
    );
  }

  static Future<ui.Image?> resolveImageUrl(String url, {BuildContext? context}) async {
    ImageProvider provider;
    if (AtlasIconLoader.i.shouldCacheImage(url)) {
      final fp = await AtlasIconLoader.i.get(url);
      if (fp == null) {
        return null;
      }
      provider = FileImage(File(fp));
    } else {
      provider = CachedNetworkImageProvider(
        CachedImage.corsProxyImage(url),
        imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
      );
    }
    if (context != null && context.mounted) {
      return resolveImage(provider, context: context);
    }
    return resolveImage(provider);
  }

  static Future<void> evictImageUrl(String url) async {
    if (AtlasIconLoader.i.shouldCacheImage(url)) {
      final fp = AtlasIconLoader.i.atlasUrlToFp(url, allowWeb: true);
      if (fp != null) {
        await FileImage(File(fp)).evict();
      }
      await AtlasIconLoader.i.deleteFromDisk(url);
      return;
    }
    await CachedNetworkImageProvider(
      CachedImage.corsProxyImage(url),
      imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
    ).evict();
  }

  // resolve one frame
  static Future<ui.Image?> resolveImage(ImageProvider provider, {BuildContext? context}) async {
    final completer = Completer<ui.Image?>();
    // context ??= kAppKey.currentContext;
    final stream = provider.resolve(
      context != null && context.mounted ? createLocalImageConfiguration(context) : ImageConfiguration.empty,
    );
    ImageStreamListener? listener;
    listener = ImageStreamListener(
      (image, synchronousCall) {
        if (completer.isCompleted) {
          return;
        }
        completer.complete(image.image);
        if (listener != null) stream.removeListener(listener);
      },
      onError: (e, s) {
        if (completer.isCompleted) {
          logger.e('onError why completed!', e, s);
          return;
        }
        print('resolve image provider failed $e');
        // FlutterError.dumpErrorToConsole(
        //     FlutterErrorDetails(exception: e, stack: s));
        completer.complete(null);
        if (listener != null) stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    return completer.future;
  }
}

typedef ImageLoaderBuilder = Widget Function(BuildContext context, ImageLoader loader);

class ImageLoaderWidget extends StatefulWidget {
  final ImageLoaderBuilder builder;
  const ImageLoaderWidget({super.key, required this.builder});

  @override
  State<ImageLoaderWidget> createState() => _ImageLoaderWidgetState();
}

class _ImageLoaderWidgetState extends State<ImageLoaderWidget> {
  final loader = ImageLoader();

  void update() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    loader.addListener(update);
  }

  @override
  void dispose() {
    loader.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, loader);
  }
}

class ImageLoader extends ChangeNotifier {
  final Map<String, ui.Image> _cachedImages = {};
  final Map<String, Completer<ui.Image?>> _tasks = {};

  Map<String, ui.Image> get images => Map.of(_cachedImages);

  int get cacheKey => Object.hashAll(_cachedImages.values);

  ui.Image? getImage(String? url) {
    final img = _cachedImages[url];
    if (img != null) return img;
    loadImage(url);
    return null;
  }

  Future<ui.Image?> loadImage(String? url) async {
    if (url == null || url.isEmpty) {
      return SynchronousFuture(null);
    }
    if (_cachedImages[url] != null) return _cachedImages[url];
    if (_tasks.containsKey(url)) {
      return _tasks[url]!.future;
    }
    final task = Completer<ui.Image?>();
    _tasks[url] = task;
    final img = await ImageActions.resolveImageUrl(url);
    if (img != null) {
      _cachedImages[url] = img;
    }
    task.complete(img);
    _tasks.remove(url);
    notifyListeners();
    return img;
  }
}
