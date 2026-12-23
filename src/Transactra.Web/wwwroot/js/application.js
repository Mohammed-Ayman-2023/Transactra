const docs=document.querySelector('#documents');
const template=docs.firstElementChild.cloneNode(true);
function renumber(){
    [...docs.children].forEach((row,i)=>row.querySelectorAll('[name],[for],[data-valmsg-for]').forEach(el=>{
        for(const attr of ['name','id','for','data-valmsg-for']) if(el.hasAttribute(attr))
            el.setAttribute(attr,el.getAttribute(attr).replace(/Documents\[\d+\]/,'Documents['+i+']').replace(/Documents_\d+__/,'Documents_'+i+'__'));
    }));
    document.querySelector('#add').disabled=docs.children.length>=3;
    docs.querySelectorAll('.remove').forEach(b=>b.disabled=docs.children.length===1);
}
document.querySelector('#add').onclick=()=>{const row=template.cloneNode(true);row.querySelectorAll('input').forEach(el=>el.value='');docs.append(row);renumber();};
docs.onclick=e=>{if(e.target.matches('.remove')){e.target.closest('fieldset').remove();renumber();}};
renumber();
