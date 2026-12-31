import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import 'package:flutter_easyloading/flutter_easyloading.dart';

import 'package:chaldea/app/modules/common/builders.dart';
import 'package:chaldea/app/modules/home/bootstrap/bootstrap.dart';
import 'package:chaldea/app/modules/root/global_fab.dart';
import 'package:chaldea/app/routes/delegate.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/packages/platform/platform.dart';
import 'package:chaldea/packages/split_route/split_route.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

import '../../routes/root_delegate.dart';
import '../common/blank_page.dart';
import 'multi_screenshots.dart';

class WindowManager extends StatefulWidget {
  final RootAppRouterDelegate delegate;

  const WindowManager({super.key, required this.delegate});

  @override
  _WindowManagerState createState() => _WindowManagerState();
}

class _TabThumbnail extends ValueNotifier<({ui.Image image, User user})?> {
  _TabThumbnail() : super(null);

  final key = GlobalKey();
  int _revision = 0;

  Future<void> capture() async {
    final boundary = key.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary || !boundary.hasSize || boundary.size.isEmpty) return;
    if (kDebugMode && boundary.debugNeedsPaint) return;

    final user = db.curUser;
    final revision = ++_revision;
    final ratio = min(1.0, 640 / boundary.size.longestSide);
    try {
      final image = await boundary.toImage(pixelRatio: ratio);
      if (revision != _revision || !identical(user, db.curUser)) {
        image.dispose();
        return;
      }
      final previous = value?.image;
      value = (image: image, user: user);
      if (previous != null) WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    } catch (_) {
      // Some platform views cannot be captured. Keep the last preview.
    }
  }

  Widget preview() {
    return db.onUserData((context, _) {
      return ValueListenableBuilder(
        valueListenable: this,
        builder: (context, snapshot, _) {
          if (snapshot == null || !identical(snapshot.user, db.curUser)) {
            return const Center(
              child: FittedBox(fit: BoxFit.scaleDown, child: Icon(Icons.web_asset, size: 28)),
            );
          }
          return ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: SizedBox.expand(
              child: RawImage(image: snapshot.image, fit: BoxFit.contain, filterQuality: FilterQuality.low),
            ),
          );
        },
      );
    });
  }

  @override
  void dispose() {
    _revision++;
    value?.image.dispose();
    super.dispose();
  }
}

class _WindowManagerState extends State<WindowManager> {
  RootAppRouterDelegate get root => widget.delegate;

  final _thumbnails = <AppRouterDelegate, _TabThumbnail>{};
  final _pending = <AppRouterDelegate>{};
  AppRouterDelegate? _visible;
  Widget? _background;
  ({MediaQueryData media, Size size, bool sidebar})? _layout;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  void _attach() {
    root.appState.addListener(_onTabsChanged);
    _onTabsChanged();
  }

  void _detach(AppState state) {
    state.removeListener(_onTabsChanged);
    for (final thumbnail in _thumbnails.values) {
      thumbnail.dispose();
    }
    _thumbnails.clear();
    _pending.clear();
    _visible = null;
    _background = null;
    _layout = null;
  }

  @override
  void didUpdateWidget(WindowManager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.delegate != root) {
      _detach(oldWidget.delegate.appState);
      _attach();
    }
  }

  @override
  void dispose() {
    _detach(root.appState);
    super.dispose();
  }

  void _onTabsChanged() {
    final state = root.appState;
    final tabs = state.children;
    final overview = state.windowState == WindowStateEnum.windowManager;
    final visible = state.windowState.isSingle ? state.activeRouter : null;
    // Capture before the next frame hides the old tab.
    if (_visible != null && visible != _visible && tabs.contains(_visible)) {
      _thumbnails[_visible]?.capture();
      if (overview) FocusManager.instance.primaryFocus?.unfocus();
    }
    _visible = visible;
    if (!overview) _pending.clear();

    // Match the tab order, keeping each image with its delegate across reorders.
    if (listEquals(tabs, _thumbnails.keys.toList())) return;
    _background = null;
    final previous = Map.of(_thumbnails);
    _thumbnails.clear();
    for (final tab in tabs) {
      if (overview && !previous.containsKey(tab)) _pending.add(tab);
      _thumbnails[tab] = previous.remove(tab) ?? _TabThumbnail();
    }
    _pending.removeAll(previous.keys);
    for (final thumbnail in previous.values) {
      WidgetsBinding.instance.addPostFrameCallback((_) => thumbnail.dispose());
    }
  }

  Widget _buildWorkspace(BuildContext context, BoxConstraints constraints) {
    final single = root.appState.windowState.isSingle;
    if (!single) Router.maybeOf(context)?.backButtonDispatcher?.takePriority();

    // Keep the page tree and its constraints stable during overview resizes.
    if (single || _layout == null) {
      _layout = (
        media: MediaQuery.of(context),
        size: constraints.biggest,
        sidebar: root.appState.showSidebar && SplitRoute.isSplit(context),
      );
    }
    final preview = _pending.firstOrNull;
    if (single || _background == null || preview != null) {
      final layout = _layout!;
      final pages = OneWindow(
        root: root,
        displayIndex: preview == null ? root.appState.activeIndex : root.appState.children.indexOf(preview),
        boundaryKeyFor: (tab) => _thumbnails[tab]!.key,
      );
      _background = MediaQuery(
        data: layout.media,
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: layout.size.width,
          maxWidth: layout.size.width,
          minHeight: layout.size.height,
          maxHeight: layout.size.height,
          child: layout.sidebar ? WrapSideBar(root: root, child: pages) : pages,
        ),
      );
    }
    // Newly created tabs have no painted layer. Paint one behind the grid per frame.
    if (preview != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_pending.remove(preview)) return;
        _thumbnails[preview]?.capture();
        setState(() {});
      });
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: !single && preview == null,
          child: ExcludeFocus(
            excluding: !single,
            child: TickerMode(enabled: single, child: _background!),
          ),
        ),
        if (!single) MultipleWindow(root: root, previewFor: (tab) => _thumbnails[tab]!.preview()),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!root.appState.dataReady) {
      if (root.appState.consentPending || db.userDataRecoveryPending) {
        return BlankPage(showIndicator: false);
      }
      return BootstrapPage();
    }
    Widget child = root.appState.windowState == WindowStateEnum.screenshot
        ? MultiScreenshots(root: root)
        : LayoutBuilder(builder: _buildWorkspace);

    final maxWidth = db.settings.display.maxWindowWidth?.toDouble();
    if ((kIsWeb || kDebugMode) && maxWidth != null) {
      if (maxWidth >= 360 && maxWidth < 1920) {
        final mq = MediaQuery.of(context);
        final size = mq.size;
        child = Scaffold(
          backgroundColor: Theme.of(context).secondaryHeaderColor,
          body: Center(
            child: Material(
              elevation: 16,
              child: ClipRect(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: MediaQuery(
                    data: mq.copyWith(size: Size(min(size.width, maxWidth), size.height)),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }
    return child;
  }
}

class WrapSideBar extends StatelessWidget {
  const WrapSideBar({super.key, required this.root, required this.child});

  final RootAppRouterDelegate root;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget listView = ListView.separated(
      padding: const EdgeInsets.all(4),
      itemCount: root.appState.children.length,
      separatorBuilder: (_, _) => const SizedBox(height: 4),
      itemBuilder: (context, index) {
        final isActive = index == root.appState.activeIndex;
        return MaterialButton(
          elevation: 1,
          shape: const CircleBorder(),
          padding: EdgeInsets.zero,
          color: isActive ? Theme.of(context).primaryColor : Theme.of(context).canvasColor,
          onPressed: () {
            root.appState.activeIndex = index;
          },
          child: AspectRatio(
            aspectRatio: 1,
            child: Center(
              child: Text(
                '${index + 1}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: isActive ? Theme.of(context).colorScheme.onPrimary : Theme.of(context).hintColor,
                ),
              ),
            ),
          ),
        );
      },
    );
    final ltr = Directionality.maybeOf(context);
    final mqData = MediaQuery.of(context)
        .removePadding(removeLeft: ltr == TextDirection.ltr, removeRight: ltr == TextDirection.rtl);
    final headerIcon = SafeArea(
      top: true,
      left: false,
      right: false,
      bottom: false,
      child: Container(
        color: Theme.of(context).primaryColorDark,
        height: kToolbarHeight,
        padding: const EdgeInsets.all(6),
        child: Icon(Icons.menu, color: Theme.of(context).colorScheme.onPrimary.withAlpha(204)),
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: SizedBox(
            width: 48,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                headerIcon,
                Flexible(
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                    child: listView,
                  ),
                ),
                const Divider(indent: 2, endIndent: 2),
                IconButton(
                  onPressed: () {
                    root.appState.addWindow();
                  },
                  icon: const Icon(Icons.add),
                  iconSize: 18,
                ),
                SafeArea(
                  top: false,
                  left: false,
                  right: false,
                  bottom: true,
                  child: IconButton(
                    onPressed: () {
                      root.appState.windowState = WindowStateEnum.windowManager;
                    },
                    icon: const Icon(Icons.grid_view),
                  ),
                ),
              ],
            ),
          ),
        ),
        VerticalDivider(color: Theme.of(context).dividerColor.withAlpha(51), width: 0),
        Expanded(
          child: MediaQuery(
            data: mqData.copyWith(size: Size(mqData.size.width - 48, mqData.size.height)),
            child: child,
          ),
        ),
      ],
    );
  }
}

class OneWindow extends StatelessWidget {
  const OneWindow({super.key, required this.root, required this.displayIndex, required this.boundaryKeyFor});

  final RootAppRouterDelegate root;
  final int displayIndex;
  final GlobalKey Function(AppRouterDelegate) boundaryKeyFor;

  @override
  Widget build(BuildContext context) {
    final tabs = root.appState.children;
    return Scaffold(
      body: IndexedStack(
        index: displayIndex,
        children: List.generate(tabs.length, (index) {
          final _delegate = tabs[index];
          final child = AppShell(
            appState: root.appState,
            routerDelegate: _delegate,
            active: index == root.appState.activeIndex && root.appState.windowState.isSingle,
          );
          final bool isActive = index == displayIndex;
          return Offstage(
            offstage: !isActive,
            child: TickerMode(
              enabled: isActive,
              child: RepaintBoundary(key: boundaryKeyFor(_delegate), child: child),
            ),
          );
        }),
      ),
      // if not set, FAB will animate from right to center
      // when showing window manager
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }
}

class MultipleWindow extends StatefulWidget {
  const MultipleWindow({super.key, required this.root, required this.previewFor});

  final RootAppRouterDelegate root;
  final Widget Function(AppRouterDelegate) previewFor;

  @override
  State<MultipleWindow> createState() => _MultipleWindowState();
}

class _MultipleWindowState extends State<MultipleWindow> {
  static double gridScrollOffset = 0;
  late final gridScrollController = ScrollController(
    initialScrollOffset: gridScrollOffset,
    onDetach: (position) => gridScrollOffset = position.pixels,
  );

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: Color.alphaBlend(Theme.of(context).highlightColor.withAlpha(204), Colors.black),
        appBar: AppBar(
          toolbarHeight: 42,
          title: const Text(kAppName),
          centerTitle: true,
          actions: [
            DropdownButton<int>(
              value: db.userData.curUserKey,
              alignment: AlignmentDirectional.centerEnd,
              items: [
                for (final (index, user) in db.userData.users.indexed)
                  DropdownMenuItem(
                    value: index,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 180),
                      child: Text(user.name, maxLines: 1),
                    ),
                  ),
              ],
              icon: Icon(Icons.arrow_drop_down, color: SharedBuilder.appBarForeground(context)),
              selectedItemBuilder: (context) => [
                for (final (index, user) in db.userData.users.indexed)
                  DropdownMenuItem(
                    value: index,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 180),
                      child: Text(
                        user.name,
                        maxLines: 1,
                        style: TextStyle(color: SharedBuilder.appBarForeground(context)),
                      ),
                    ),
                  ),
              ],
              onChanged: (index) {
                if (index != null) {
                  db.userData.curUserKey = index;
                  EasyDebounce.debounce('itemCenter.init', const Duration(seconds: 1), () {
                    db.itemCenter.init();
                  });
                  db.notifyUserdata();
                }
                setState(() {});
              },
              underline: const SizedBox(),
            ),
          ],
          bottom: FixedHeight.tabBar(
            TabBar(
              tabs: [
                const Tab(text: 'Tabs'),
                Tab(text: S.current.history),
                const Tab(text: "Bookmarks"),
              ],
            ),
          ),
        ),
        body: TabBarView(
          children: [
            KeepAliveBuilder(builder: buildGrid),
            KeepAliveBuilder(builder: buildHistory),
            KeepAliveBuilder(builder: (context) => db.onUserData((context, snapshot) => buildBookmarks(context))),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          child: const Icon(Icons.add),
          onPressed: () {
            widget.root.appState.addWindow();
          },
        ),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      ),
    );
  }

  Widget buildGrid(BuildContext context) {
    final windowSize = MediaQuery.of(context).size;
    int crossCount = windowSize.width ~/ 300;
    return SafeArea(
      child: GridView.count(
        controller: gridScrollController,
        crossAxisCount: max(crossCount, 2),
        childAspectRatio: windowSize.aspectRatio,
        padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 8, 72),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        children: [
          for (final (index, child) in widget.root.appState.children.indexed)
            Stack(
              key: ObjectKey(child),
              fit: StackFit.expand,
              children: [
                WindowThumb(root: widget.root, index: index, preview: widget.previewFor(child)),
                // AppKit skips native hit testing where Flutter paints an overlay above a platform view.
                if (PlatformU.isMacOS)
                  IgnorePointer(child: ColoredBox(color: Theme.of(context).colorScheme.scrim.withAlpha(4))),
              ],
            ),
        ],
      ),
    );
  }

  Widget buildHistory(BuildContext context) {
    return Scaffold(
      body: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemBuilder: (context, index) {
          final url = AppRouterDelegate.urlHistory[AppRouterDelegate.urlHistory.length - 1 - index];
          return ListTile(
            dense: true,
            title: Text(url),
            onTap: () {
              widget.root.appState.activeRouter.push(url: url);
              widget.root.appState.windowState = WindowStateEnum.single;
            },
          );
        },
        itemCount: AppRouterDelegate.urlHistory.length,
      ),
    );
  }

  Widget buildBookmarks(BuildContext context) {
    final bookmarks = db.settings.bookmarks.bookmarks;
    return Scaffold(
      body: ReorderableListView.builder(
        itemBuilder: (context, index) {
          final bookmark = bookmarks[index];
          return ListTile(
            key: ObjectKey(bookmark),
            title: Text(bookmark.name ?? bookmark.url),
            subtitle: bookmark.name == null ? null : Text(bookmark.url),
            onLongPress: () {
              SimpleConfirmDialog(
                title: Text(S.current.delete),
                content: Text(bookmark.url),
                onTapOk: () {
                  bookmarks.remove(bookmark);
                  db.notifyUserdata();
                },
              ).showDialog(context);
            },
            onTap: () {
              widget.root.appState.activeRouter.push(url: bookmark.url);
              widget.root.appState.windowState = WindowStateEnum.single;
            },
          );
        },
        itemCount: bookmarks.length,
        onReorderItem: (int oldIndex, int newIndex) {
          final item = bookmarks.removeAt(oldIndex);
          bookmarks.insert(newIndex, item);
          db.notifyUserdata();
        },
      ),
    );
  }
}

class WindowThumb extends StatelessWidget {
  const WindowThumb({
    super.key,
    required this.root,
    required this.index,
    this.absorbPointer = true,
    this.gesture = true,
    this.showTitle = true,
    this.preview,
  });

  final RootAppRouterDelegate root;
  final int index;
  final bool absorbPointer;
  final bool gesture;
  final bool showTitle;
  final Widget? preview;

  @override
  Widget build(BuildContext context) {
    final childDelegate = root.appState.children[index];
    final url = childDelegate.currentConfiguration?.url;
    final size = MediaQuery.of(context).size;
    Widget child = AbsorbPointer(
      absorbing: absorbPointer,
      child:
          preview ??
          LayoutBuilder(
            builder: (context, constraints) {
              final biggest = constraints.biggest;
              return FittedBox(
                fit: BoxFit.contain,
                child: SizedBox.fromSize(
                  size: biggest.isFinite ? Size(size.width, size.width / biggest.aspectRatio) : size,
                  child: childDelegate.build(context),
                ),
              );
            },
          ),
      // child: FittedBox(
      //   fit: BoxFit.contain,
      //   child: SizedBox.fromSize(
      //     size: MediaQuery.of(context).size,
      //     child: childDelegate.build(context),
      //   ),
      // ),
    );
    // child = Stack(
    //   // alignment: Alignment.bottomLeft,
    //   children: [
    //     Positioned.fill(child: child),
    //     Positioned(
    //       bottom: 0,
    //       left: 0,
    //       right: 0,
    //       child: buildTitleBar(context, url),
    //     ),
    //   ],
    // );
    child = Column(
      children: [
        Expanded(child: child),
        buildTitleBar(context, url),
      ],
    );

    if (gesture) {
      child = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          root.appState.activeIndex = index;
          root.appState.windowState = WindowStateEnum.single;
          WindowManagerFab.markNeedRebuild();
        },
        onLongPress: () {
          showDialog(
            context: context,
            builder: (BuildContext context) {
              Widget child = SimpleDialog(
                title: Text('Window $index'),
                children: [
                  ListTile(
                    enabled: url != null && url.isNotEmpty,
                    title: Text('Copy URL'),
                    onTap: url == null || url.isEmpty
                        ? null
                        : () async {
                            Navigator.pop(context);
                            final fullUrl = ChaldeaUrl.deepLink(url);
                            await copyToClipboard(fullUrl);
                            EasyLoading.showToast('${S.current.copied}\n$fullUrl');
                          },
                  ),
                  kIndentDivider,
                  ListTile(
                    enabled: index > 0,
                    title: Text('Move Up'),
                    onTap: () {
                      Navigator.pop(context);
                      root.appState.onReorderItem(index, index - 1);
                    },
                  ),
                  ListTile(
                    enabled: index < root.appState.children.length - 1,
                    title: Text('Move Down'),
                    onTap: () {
                      Navigator.pop(context);
                      root.appState.onReorderItem(index, index + 1);
                    },
                  ),
                  kIndentDivider,
                  ListTile(
                    enabled: index > 0,
                    title: Text('Move Top'),
                    onTap: () {
                      Navigator.pop(context);
                      root.appState.onReorderItem(index, 0);
                    },
                  ),
                  ListTile(
                    enabled: index < root.appState.children.length - 1,
                    title: Text('Move Bottom'),
                    onTap: () {
                      Navigator.pop(context);
                      root.appState.onReorderItem(index, root.appState.children.length - 1);
                    },
                  ),
                ],
              );
              return ListTileTheme.merge(child: child, contentPadding: const EdgeInsets.symmetric(horizontal: 24.0));
            },
          );
        },
        child: child,
      );
    }

    return child;
  }

  Widget buildTitleBar(BuildContext context, String? url) {
    if (!showTitle) {
      return GestureDetector(
        onTap: () {
          root.appState.activeIndex = index;
        },
        behavior: HitTestBehavior.opaque,
        child: const SizedBox(width: double.infinity, height: 8),
      );
    }

    Widget bookmarkButton = db.onUserData((context, snapshot) {
      final hasUrl = url != null && url != '/';
      final inBookmark = hasUrl && db.settings.bookmarks.bookmarks.any((e) => e.url == url);
      if (!hasUrl) return const SizedBox.shrink();
      return IconButton(
        onPressed: () async {
          if (inBookmark) {
            final index = db.settings.bookmarks.bookmarks.indexWhere((e) => e.url == url);
            if (index >= 0) {
              db.settings.bookmarks.bookmarks.removeAt(index);
            }
            EasyLoading.showInfo("Removed from Bookmark");
          } else {
            final name = await InputCancelOkDialog(
              title: "Remark",
              maxLines: 1,
              helperText: "url: $url",
            ).showDialog(context);
            print([name, name.runtimeType]);
            if (name is! String || name.trim().isEmpty) return;
            final bookmark = BookmarkEntry(name: name.trim(), url: url);
            db.settings.bookmarks.bookmarks.insert(0, bookmark);
            EasyLoading.showInfo("Added to Bookmark");
          }
          db.notifyUserdata();
        },
        icon: Icon(inBookmark ? Icons.star : Icons.star_border),
        color: Colors.yellowAccent,
        padding: const EdgeInsets.all(4),
        iconSize: 16,
        constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
        style: IconButton.styleFrom(tapTargetSize: .shrinkWrap),
      );
    });

    Widget closeButton = IconButton(
      onPressed: () {
        if (root.appState.children.length <= 1) return;
        root.appState.removeWindow(index);
      },
      icon: const Icon(Icons.clear),
      padding: const EdgeInsets.all(4),
      iconSize: 16,
      constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
      style: IconButton.styleFrom(tapTargetSize: .shrinkWrap),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).secondaryHeaderColor.withAlpha(204),
        border: Border(
          top: BorderSide(width: 1, color: Theme.of(context).dividerColor),
          bottom: BorderSide(
            width: 3,
            color: index == root.appState.activeIndex ? Theme.of(context).colorScheme.primary : Colors.transparent,
          ),
        ),
      ),
      child: GestureDetector(
        onTap: () {
          root.appState.activeIndex = index;
        },
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 0, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  "[$index] ${url ?? ""}".breakWord,
                  style: Theme.of(context).textTheme.bodySmall,
                  maxLines: 2,
                ),
              ),
              bookmarkButton,
              closeButton,
            ],
          ),
        ),
      ),
    );
  }
}
