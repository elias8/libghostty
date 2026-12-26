import 'dart:convert';

import 'package:libghostty/libghostty.dart';

void main() {
  final terminal = Terminal(cols: 40, rows: 2);
  final search = Search(terminal);
  try {
    terminal.scrollbackMaxLines = 100;
    terminal.write(utf8.encode('error: missing file\r\nERROR: invalid name'));

    // ASCII letters match regardless of case.
    search
      ..setNeedle('error')
      ..run();
    print('Matches: ${search.totalMatches}');

    // The newest match comes first and keeps its original spelling.
    search.selectNext();
    if (search.selectedMatch case final match?) {
      print('Current match: ${terminal.formatSelection(selection: match)}');
    }

    // Refresh the search after the first line scrolls into history.
    terminal.write(utf8.encode('\r\nerror: file is empty'));
    search.run();
    print('Matches after more output: ${search.totalMatches}');
  } finally {
    search.dispose();
    terminal.dispose();
  }
}
