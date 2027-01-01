package dev.daiassistant.ide;
import com.intellij.openapi.actionSystem.*;
import java.awt.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import javax.swing.*;
import java.util.concurrent.TimeUnit;

public final class Ask extends AnAction {
  @Override public ActionUpdateThread getActionUpdateThread() {
    return ActionUpdateThread.BGT;
  }
  @Override public void actionPerformed(AnActionEvent event) {
    var editor = event.getData(CommonDataKeys.EDITOR);
    String selection = editor == null ? null : editor.getSelectionModel().getSelectedText();
    JTextArea input = new JTextArea(selection == null ? "" : selection, 10, 52);
    input.setLineWrap(true);
    int choice = JOptionPane.showConfirmDialog(null, new JScrollPane(input),
        "An lokales dai senden", JOptionPane.OK_CANCEL_OPTION);
    if (choice != JOptionPane.OK_OPTION || input.getText().isBlank()) return;
    String prompt = input.getText();
    JTextArea output = new JTextArea("Anfrage läuft …", 22, 72);
    output.setEditable(false);
    output.setLineWrap(true);
    output.setWrapStyleWord(true);
    JDialog dialog = new JDialog((Frame)null, "dai · Ollama", false);
    dialog.setDefaultCloseOperation(WindowConstants.DISPOSE_ON_CLOSE);
    dialog.add(new JScrollPane(output));
    dialog.pack();
    dialog.setLocationRelativeTo(null);
    dialog.setVisible(true);
    new SwingWorker<String, Void>() {
      @Override protected String doInBackground() throws Exception {
        File cli = new File(System.getProperty("user.home"), ".local/bin/dai");
        Process process = new ProcessBuilder(cli.getAbsolutePath(), "--stdin")
            .directory(new File(System.getProperty("user.home"))).redirectErrorStream(true).start();
        try {
          try (Writer w = new OutputStreamWriter(process.getOutputStream(), StandardCharsets.UTF_8)) {
            w.write(prompt);
          }
          return new String(process.getInputStream().readAllBytes(), StandardCharsets.UTF_8);
        } finally {
          if (!process.waitFor(1,TimeUnit.SECONDS)) process.destroyForcibly();
        }
      }
      @Override protected void done() {
        try { output.setText(get()); }
        catch (Exception ex) { output.setText(ex.getMessage()); }
        output.setCaretPosition(0);
      }
    }.execute();
  }
}
