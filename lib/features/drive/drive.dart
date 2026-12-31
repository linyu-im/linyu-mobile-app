import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/contacts/contacts.dart';
import 'package:linyu/im/media.dart';
import 'package:linyu/platform/picker.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/page_motion.dart';
import 'package:linyu/ui/people.dart';

class Drive extends ConsumerStatefulWidget {
  const Drive({super.key, this.picker = false, this.active = true});
  final bool active;
  final bool picker;
  @override
  ConsumerState<Drive> createState() => _DriveState();
}

class _DriveState extends ConsumerState<Drive> {
  String location = '', query = '', folder = '';
  bool grid = false, sorted = false, searching = false, expanded = false;
  bool returning = false;
  bool get home => location.isEmpty && !searching;
  double? progress;
  bool picking = false;
  String get parent => folder.isEmpty ? 'root' : folder;
  void enter(VoidCallback change) {
    setState(() {
      returning = false;
      change();
    });
  }

  void back() {
    if (searching) FocusScope.of(context).unfocus();
    setState(() {
      returning = true;
      if (searching) {
        query = '';
        searching = false;
      } else if (folder.isNotEmpty) {
        final up = ref
            .read(workspaceProvider)
            .files
            .where((f) => f.id == folder)
            .firstOrNull
            ?.parent;
        folder = up == null || up == 'root' ? '' : up;
      } else {
        location = '';
      }
    });
  }

  Future<void> upload() async {
    if (picking || progress != null) return;
    picking = true;
    final destination = parent;
    final w = ref.read(workspaceProvider);
    final ctrl = ref.read(workspaceProvider.notifier);
    try {
      final file = await pickFile(remaining: w.quota == 0 ? 1 << 30 : w.quota - w.used);
      if (file == null || !mounted) return;
      setState(() => progress = 0);
      final ok = await ctrl.uploadFile(file, destination, (value) {
        if (mounted) setState(() => progress = value);
      });
      if (mounted && ok) context.toast('已上传到网盘');
    } on Exception {
      if (mounted) context.toast('无法添加文件，请检查剩余空间和权限');
    } finally {
      picking = false;
      if (mounted) setState(() => progress = null);
    }
  }

  Future<void> create() async {
    final key = await choose(context, '我的云盘', [
      option('ArrowUp', '上传文件'),
      option('FolderPlus', '新建文件夹'),
    ]);
    if (!mounted || key == null) return;
    final ctrl = ref.read(workspaceProvider.notifier);
    if (key == '新建文件夹') {
      final destination = parent;
      await editText(
        context,
        '新建文件夹',
        '',
        onSave: (name) async {
          if (!mounted) return false;
          if (ctrl.current.files.any((f) => f.parent == destination && f.name == name)) {
            ctrl.report('当前目录已有同名文件或文件夹');
            return false;
          }
          return ctrl.driveAction('dir/create', {'parentId': destination, 'dirName': name});
        },
      );
    } else {
      await upload();
    }
  }

  Widget categoryBar() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 6),
    child: LayoutBuilder(
      builder: (context, bounds) {
        final c = context.c;
        final categories = [
          ('全部文件', 'file-folder', c.accent),
          ('图片', 'file-image', Color(c.dark ? 0xff66cebb : 0xff0bb1a5)),
          ('文档', 'file-document', Color(c.dark ? 0xffaba6fa : 0xff6875ff)),
          ('表格', 'file-list', Color(c.dark ? 0xff69c1e0 : 0xff1ba3ce)),
        ];
        final cell = bounds.maxWidth / (categories.length + (widget.picker ? 0 : 1));
        final unit = MediaQuery.textScalerOf(context).scale(12.5);
        Widget shortcut(String name, String icon, Color tint, VoidCallback open) {
          final short = name == '全部文件' && 4 * unit > cell;
          return Expanded(
            flex: !short && unit * name.length > cell ? 4 : 3,
            child: hit(
              Column(
                children: [
                  Container(
                    width: 39,
                    height: 39,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: c.dark ? .12 : .09),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: glyph(icon, size: 22, color: tint),
                  ),
                  gap(7),
                  label(
                    short ? '全部' : name,
                    size: 12.5,
                    lines: null,
                    align: TextAlign.center,
                    color: c.dark ? c.sub : null,
                  ),
                ],
              ),
              open,
            ),
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (name, icon, color) in categories)
              shortcut(name, icon, color, () => enter(() => location = name)),
            if (!widget.picker)
              shortcut(
                '回收站',
                'trash',
                Color(c.dark ? 0xffe9a77e : 0xffe98551),
                () => context.push('/recycle'),
              ),
          ],
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final w = ref.watch(workspaceProvider);
    final ctrl = ref.read(workspaceProvider.notifier);
    final recent = [
      for (final k in w.recent) ...w.files.where((f) => f.id == k),
      ...w.files.where((f) => !f.directory && !w.recent.contains(f.id)),
    ];
    final visible = home
        ? recent.take(6).toList()
        : (location == '最近访问' ? recent : w.files).where((f) {
            if (f.directory) return false;
            if (searching) return f.name.toLowerCase().contains(query.toLowerCase());
            return switch (location) {
              '图片' => f.kind == 'img',
              '文档' => ['docx', 'pdf', 'txt'].contains(f.kind),
              '表格' => f.kind == 'xlsx',
              '全部文件' => f.parent == parent,
              _ => true,
            };
          }).toList();
    final showFolders = location == '全部文件' && !searching;
    final folders = showFolders
        ? w.files.where((f) => f.directory && f.parent == parent).toList()
        : <DriveFile>[];
    if (!home && sorted) {
      int byName(DriveFile a, DriveFile b) => a.name.compareTo(b.name);
      visible.sort(byName);
      folders.sort(byName);
    }
    void open(DriveFile file) {
      ctrl.recent(file.id);
      if (widget.picker) {
        Navigator.pop(context, file);
        return;
      }
      context.push('/file', extra: file);
    }

    void share(DriveFile file) => context.push(
      '/forward',
      extra: Message(id: 0, text: '[云盘分享] ${file.name}', file: file, cloud: true),
    );
    final canAdd = !widget.picker && location == '全部文件' && !searching;
    final actions = [
      tool(
        context,
        grid ? 'List' : 'SquaresFour',
        '切换布局',
        () => setState(() => grid = !grid),
        inset: (home && !widget.picker) || canAdd ? UiSize.pairInset : 0,
      ),
      tool(
        context,
        'search',
        '搜索网盘',
        () => enter(() => searching = true),
        inset: -UiSize.pairInset,
      ),
    ];
    final ratio = w.quota > 0 ? (w.used / w.quota).clamp(0.0, 1.0) : 0.0;
    final percent = ratio > 0 && ratio < .01
        ? '<1'
        : ratio < 1 && ratio > .99
        ? '>99'
        : (ratio * 100).round().toString();
    Widget fileRow(DriveFile f) => hit(
      Container(
        padding: edge,
        child: Row(
          children: [
            fileIcon(f, 38),
            gap(12),
            Expanded(
              child: Container(
                constraints: const BoxConstraints(minHeight: 64),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: c.line)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          label(f.name, weight: medium),
                          gap(3),
                          label(f.size, size: 12, color: c.muted),
                        ],
                      ),
                    ),
                    if (!widget.picker)
                      hit(
                        SizedBox(
                          width: 44,
                          height: 44,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: glyph('share', color: c.muted, size: 20),
                          ),
                        ),
                        () => share(f),
                        hint: '分享${f.name}',
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      () => open(f),
    );
    return PopScope(
      canPop: (home && !expanded) || !widget.active,
      onPopInvokedWithResult: (ok, _) {
        if (!ok && widget.active) {
          if (home && expanded) {
            setState(() => expanded = false);
          } else {
            back();
          }
        }
      },
      child: _DrivePages(
        returning: returning,
        animate: widget.active && !MediaQuery.disableAnimationsOf(context),
        child: Column(
          key: ValueKey((location, folder, searching)),
          children: [
            if (home && !widget.picker)
              mainHead(context, ['我的云盘'], actions: actions)
            else
              head(
                context,
                searching
                    ? '搜索网盘'
                    : folder.isNotEmpty
                    ? w.files.where((item) => item.id == folder).firstOrNull?.name ?? '全部文件'
                    : home
                    ? '选择文件'
                    : location,
                back: home ? null : back,
                trailing: searching
                    ? null
                    : tool(context, 'search', '搜索网盘', () => enter(() => searching = true)),
              ),
            if (progress != null) LinearProgressIndicator(value: progress),
            if (searching)
              searchField(context, '搜索文件', (s) => setState(() => query = s), focus: true),
            Expanded(
              key: PageStorageKey((location, folder, searching)),
              child: contentList(
                emptyState: visible.isEmpty && folders.isEmpty
                    ? empty(
                        context,
                        searching
                            ? '没有找到相关文件'
                            : home || location == '最近访问'
                            ? '暂无最近访问记录'
                            : showFolders
                            ? '这里还没有文件'
                            : '还没有$location',
                        art: searching ? EmptyArt.search : EmptyArt.drive,
                        description: searching ? '换个文件名或关键词试试' : null,
                        actionLabel: '上传文件',
                        onAction:
                            !searching &&
                                !widget.picker &&
                                (home || showFolders || location == '最近访问') &&
                                progress == null
                            ? upload
                            : null,
                      )
                    : null,
                children: [
                  if (home) ...[
                    if (!widget.picker)
                      Padding(
                        padding: edge,
                        child: Material(
                          color: c.dark ? c.panel : c.pinned,
                          elevation: c.dark ? 0 : 2,
                          shadowColor: c.shadow,
                          surfaceTintColor: Colors.transparent,
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            side: BorderSide(color: c.line),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: hit(
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Wrap(
                                          alignment: WrapAlignment.spaceBetween,
                                          crossAxisAlignment: WrapCrossAlignment.center,
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: [
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                glyph('drive', size: 19, color: c.link),
                                                gap(7),
                                                label('存储空间', size: 14, weight: bold),
                                              ],
                                            ),
                                            label(
                                              w.quota > 0
                                                  ? '${bytesText(w.used)} / ${bytesText(w.quota)}'
                                                  : '已使用 ${bytesText(w.used)}',
                                              size: 13,
                                              color: c.dark ? c.sub : c.muted,
                                              lines: null,
                                            ),
                                          ],
                                        ),
                                      ),
                                      gap(c.dark ? 9 : 5),
                                      label('$percent%', size: 13, color: c.link, weight: bold),
                                      gap(6),
                                      glyph(
                                        expanded ? 'CaretDown' : 'right-arrow',
                                        size: 14,
                                        color: c.muted,
                                      ),
                                    ],
                                  ),
                                  gap(11),
                                  LinearProgressIndicator(
                                    value: ratio,
                                    minHeight: 5,
                                    borderRadius: BorderRadius.circular(5),
                                    color: c.dark ? c.accent : blue,
                                    backgroundColor: c.dark
                                        ? c.ink.withValues(alpha: .16)
                                        : const Color(0xffdfe3e8),
                                  ),
                                  if (expanded)
                                    for (final (name, k) in [
                                      ('图片', 'img'),
                                      ('视频', 'video'),
                                      ('文档和表格', 'doc'),
                                      ('剩余空间', 'free'),
                                    ])
                                      Padding(
                                        padding: const EdgeInsets.only(top: 10),
                                        child: Row(
                                          children: [
                                            Expanded(child: label(name, size: 14)),
                                            label(
                                              bytesText(
                                                k == 'free'
                                                    ? (w.quota - w.used).clamp(0, 1 << 62)
                                                    : w.files
                                                          .where(
                                                            (f) => k == 'doc'
                                                                ? !['img', 'video'].contains(f.kind)
                                                                : f.kind == k,
                                                          )
                                                          .fold<int>(0, (sum, f) => sum + f.bytes),
                                              ),
                                              size: 13,
                                              color: c.muted,
                                            ),
                                          ],
                                        ),
                                      ),
                                ],
                              ),
                            ),
                            () => setState(() => expanded = !expanded),
                          ),
                        ),
                      ),
                    categoryBar(),
                    if (c.dark)
                      SizedBox(height: 9, child: Center(child: line(context, start: 16, end: 16)))
                    else
                      Container(height: 9, color: c.page),
                    Padding(
                      padding: edge,
                      child: Row(
                        children: [
                          Expanded(child: label('最近访问', weight: bold)),
                          hit(
                            SizedBox(
                              height: 48,
                              child: Row(
                                children: [
                                  label('查看全部', size: 13, color: c.muted),
                                  glyph('right-arrow', size: 16, color: c.muted),
                                ],
                              ),
                            ),
                            () => enter(() => location = '最近访问'),
                          ),
                        ],
                      ),
                    ),
                  ] else
                    Row(
                      children: [
                        gap(16),
                        Expanded(
                          child: label(
                            '共 ${visible.length + folders.length} 项',
                            size: 13,
                            color: c.muted,
                          ),
                        ),
                        inlineAction(
                          context,
                          sorted ? '按时间' : '按名称',
                          () => setState(() => sorted = !sorted),
                          muted: true,
                        ),
                        actions.first,
                        if (canAdd)
                          tool(context, 'create', '添加文件', create, inset: -UiSize.pairInset),
                      ],
                    ),
                  if (showFolders)
                    for (final dir in folders)
                      Row(
                        children: [
                          Expanded(
                            child: tile(
                              context,
                              dir.name,
                              () => enter(() => folder = dir.id),
                              icon: 'folder',
                            ),
                          ),
                          if (!widget.picker)
                            tool(context, 'more', '文件夹操作', () => context.push('/file', extra: dir)),
                        ],
                      ),
                  if (grid && visible.isNotEmpty)
                    GridView.count(
                      primary: false,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisCount: 3,
                      padding: edge,
                      children: [
                        for (final file in visible)
                          hit(
                            Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Flexible(child: fileIcon(file, 54)),
                                gap(7),
                                label(file.name, size: 13, weight: medium),
                              ],
                            ),
                            () => open(file),
                          ),
                      ],
                    )
                  else
                    ...visible.map(fileRow),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keep only the outgoing widget during motion. Layout changes and provider
/// updates rebuild the active page without rebuilding the departing file list.
class _DrivePages extends StatefulWidget {
  const _DrivePages({required this.returning, required this.animate, required this.child});
  final bool returning;
  final bool animate;
  final Widget child;

  @override
  State<_DrivePages> createState() => _DrivePagesState();
}

class _DrivePagesState extends State<_DrivePages> with SingleTickerProviderStateMixin {
  static const _motion = HorizontalPageTransitions();
  late final _progress = AnimationController(
    vsync: this,
    duration: _motion.transitionDuration,
    reverseDuration: _motion.reverseTransitionDuration,
  );
  Widget? _previous;

  @override
  void didUpdateWidget(_DrivePages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.animate) {
      _progress.stop();
      _previous = null;
      return;
    }
    if (widget.child.key == oldWidget.child.key) return;
    // An immediate Back reverses the same slide at its current position.
    final reversing = widget.child.key == _previous?.key;
    _previous = oldWidget.child;
    final done = widget.returning
        ? _progress.reverse(from: reversing ? null : 1)
        : _progress.forward(from: reversing ? null : 0);
    unawaited(
      done.then<void>((_) {
        if (mounted) setState(() => _previous = null);
      }),
    );
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  Widget _page(Widget child, {bool outgoing = false}) {
    final front = widget.returning == outgoing;
    return IgnorePointer(
      key: child.key,
      ignoring: outgoing,
      child: ExcludeFocus(
        excluding: outgoing,
        child: ExcludeSemantics(
          excluding: outgoing,
          child: PageSlide(
            entering: _previous != null && front ? _progress : kAlwaysCompleteAnimation,
            covering: _previous != null && !front ? _progress : kAlwaysDismissedAnimation,
            child: Material(color: context.c.bg, child: child),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final previous = _previous;
    return PrimaryScrollController.none(
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (previous != null && !widget.returning) _page(previous, outgoing: true),
            _page(widget.child),
            if (previous != null && widget.returning) _page(previous, outgoing: true),
          ],
        ),
      ),
    );
  }
}

class FileDetail extends ConsumerWidget {
  const FileDetail(this.file, {super.key, this.source});
  final DriveFile file;
  final ({Message message, String sourceSession})? source;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = ref.watch(workspaceProvider);
    final ctrl = ref.read(workspaceProvider.notifier);
    final saved = source != null && !source!.message.cloud
        ? null
        : w.files.where((f) => f.id == file.id).firstOrNull;
    final f = saved ?? file;
    final directories = {
      for (final dir in w.files)
        if (dir.directory) dir.id: dir,
    };
    Iterable<DriveFile> ancestors(String id) sync* {
      final seen = <String>{};
      while (id != 'root' && seen.add(id)) {
        final found = directories[id];
        if (found == null) break;
        yield found;
        id = found.parent;
      }
    }

    String nameOf(String id) =>
        ['我的云盘', ...ancestors(id).map((dir) => dir.name).toList().reversed].join('/');

    Future<String?> destination({required bool moving}) async {
      bool allowed(DriveFile dir) {
        if (!moving) return true;
        if (dir.id == f.parent) return false;
        if (!f.directory) return true;
        return !(dir.folder ?? '').split('/').contains(f.id) &&
            !ancestors(dir.id).any((parent) => parent.id == f.id);
      }

      final choices = [
        if (!moving || f.parent != 'root') option('drive', '我的云盘', value: 'root'),
        for (final dir in directories.values)
          if (allowed(dir)) option('folder', nameOf(dir.id), value: dir.id),
      ];
      if (choices.isEmpty) {
        context.toast('没有可移动到的其他文件夹');
        return null;
      }
      return choose(context, moving ? '选择文件夹' : '保存到', choices);
    }

    Future<void> download() async {
      try {
        final response = await downloadFile(f.url!);
        final result = await FilePicker.saveFileFromStream(
          fileName: f.name.split(RegExp(r'[/\\]')).last,
          data: response.data!.stream,
        );
        if (context.mounted && result != null) context.toast('已保存到本机');
      } on Exception {
        if (context.mounted) context.toast('导出失败，请检查文件和权限');
      }
    }

    return screen(
      context,
      '文件详情',
      ListView(
        children: [
          gap(32),
          Center(
            child: hit(
              fileIcon(f, 88),
              f.image == null ? null : () => preview(context, art(f.image!, fit: BoxFit.contain)),
            ),
          ),
          gap(18),
          label(f.name, weight: bold, align: TextAlign.center, lines: null),
          gap(8),
          label(f.size, size: 14, color: context.c.muted, align: TextAlign.center),
          gap(30),
          section(context, [
            if (f.image != null)
              tile(
                context,
                f.kind == 'video' ? '查看视频封面' : '查看原图',
                () => preview(context, art(f.image!, fit: BoxFit.contain)),
                icon: 'image',
              ),
            if (f.url != null && !f.directory)
              tile(context, '保存到本机', download, icon: 'DownloadSimple'),
            if (saved == null && f.url == null)
              tile(context, '保存到网盘', () async {
                final target = await destination(moving: false);
                if (target == null || !context.mounted) return;
                if (await ctrl.driveAction('file/transfer', {
                      'spaceFileIds': [f.id],
                      'targetDirId': target,
                    }) &&
                    context.mounted) {
                  context.toast('已存入我的云盘');
                  context.pop();
                }
              }, icon: 'drive'),
            tile(
              context,
              '分享给好友',
              () => context.push(
                '/forward',
                extra:
                    source ??
                    Message(
                      id: 0,
                      text: '[云盘分享] ${f.name}',
                      file: f,
                      cloud: saved != null || f.url == null,
                    ),
              ),
              icon: 'share',
            ),
            if (saved != null) ...[
              tile(context, '重命名', () async {
                await editText(
                  context,
                  '重命名',
                  f.name,
                  max: 96,
                  onSave: (name) async {
                    if (!context.mounted) return false;
                    final latest = ctrl.current.files.where((file) => file.id == f.id).firstOrNull;
                    if (latest == null || latest.name != f.name) {
                      ctrl.report('文件已变更，请返回列表重新查看');
                      return false;
                    }
                    return ctrl.driveAction('file/rename', {'spaceFileId': f.id, 'newName': name});
                  },
                );
              }, icon: 'edit'),
              tile(
                context,
                '移动到',
                () async {
                  final dir = await destination(moving: true);
                  if (dir != null && context.mounted) {
                    await ctrl.driveAction('file/move', {
                      'spaceFileIds': [f.id],
                      'targetParentId': dir,
                    });
                  }
                },
                value: nameOf(f.parent),
                icon: 'folder',
              ),
              tile(
                context,
                f.directory ? '删除文件夹' : '删除文件',
                () async {
                  if (await confirm(
                        context,
                        '将「${f.name}」移入回收站？',
                        description: f.directory ? '文件夹及其内容可在回收站中还原。' : '可在回收站中还原此文件。',
                        ok: '移入回收站',
                        danger: true,
                      ) &&
                      context.mounted) {
                    if (!await ctrl.driveAction('file/delete', {
                          'spaceFileIds': [f.id],
                        }) ||
                        !context.mounted) {
                      return;
                    }
                    context.toast('已移入回收站');
                    context.pop();
                  }
                },
                icon: 'trash',
                color: context.c.danger,
              ),
            ],
          ]),
        ],
      ),
    );
  }
}
