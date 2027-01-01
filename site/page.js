const command=document.querySelector('#cmd'), output=document.querySelector('#result');
const samples=[
  [command.textContent,output.textContent],
  ['gh dai flutter tools .','Dart MCP starten? [j/N] j\n\nanalyze_files\nwidget_inspector\nhot_reload'],
  ['gh dai --stream "Was ist ein Widget?"','Ein Widget beschreibt einen Teil der\nBenutzeroberfläche. Text zeigt zum\nBeispiel eine Zeichenfolge an.']
];
document.querySelectorAll('.tabs button').forEach(button=>{
  button.onclick=()=>{
    document.querySelectorAll('.tabs button').forEach(b=>b.setAttribute('aria-pressed',String(b===button)));
    [command.textContent,output.textContent]=samples[Number(button.dataset.id)];
  };
});
document.querySelectorAll('.copy button').forEach(button=>{
  button.onclick=async()=>{
    const source=button.previousElementSibling;
    try{await navigator.clipboard.writeText(source.textContent);button.textContent='Kopiert';}
    catch{window.getSelection().selectAllChildren(source);button.textContent='Markiert';}
    setTimeout(()=>button.textContent='Kopieren',1800);
  };
});
