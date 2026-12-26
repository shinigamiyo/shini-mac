// Static vectors from the Shini Teams Figma library. No data from meetings enters this markup.
function signature(){
 const stops=[[40,75,218],[88,128,255],[67,54,208],[135,104,248],[158,133,250],[250,132,110]]
 const N=146,g=(t,p,w)=>Math.exp(-((t-p)*(t-p))/(w*w)),f=x=>x.toFixed(2)
 let paths=''
 for(let i=0;i<N;i++){
  const t=i/(N-1),x=12+478*t
  const amp=2+15*g(t,.13,.06)+73*g(t,.35,.105)+37*g(t,.54,.11)+58*g(t,.71,.09)+17*g(t,.88,.063)
  const cy=110-22*Math.sin(12*t-1.6)*Math.sin(t*Math.PI)-7*Math.sin(t*23)
  const shear=(-.32*Math.cos(t*9)+.2*Math.sin(t*24))*amp
  const w=(.14+.145*(1+Math.cos(22*t)))*amp
  const z=Math.min(4.999,t*5),j=Math.floor(z),q=z-j
  const color='#'+stops[j].map((n,k)=>Math.round(n+(stops[j+1][k]-n)*q).toString(16).padStart(2,'0')).join('')
  const px=x-shear,py=cy-amp,ex=x+shear,ey=cy+amp
  const d='M'+f(px)+' '+f(py)+' C'+f(px+1.33*w)+' '+f(py)+' '+f(ex+1.33*w)+' '+f(ey)+' '+f(ex)+' '+f(ey)+' C'+f(ex-1.33*w)+' '+f(ey)+' '+f(px-1.33*w)+' '+f(py)+' '+f(px)+' '+f(py)+'Z'
  paths+='<path d="'+d+'" stroke="'+color+'" stroke-width="'+f(1.14-.16*Math.sin(t*10))+'" opacity="'+f(.77+.2*Math.cos(t*8))+'"/>'
 }
 return '<svg width="502" height="226" viewBox="0 0 502 226" fill="none" xmlns="http://www.w3.org/2000/svg">'+paths+'</svg>'
}

export const waveform = signature();
export const service=['Google Meet','Телемост','Zoom'];
export const logo=[
   '<path fill="#00832D" d="M1 7h15v14H5a4 4 0 0 1-4-4z"/><path fill="#00AC47" d="M16 10l7-5v14l-7-5z"/><path fill="#FFBA00" d="M1 8l5-5v6H1z"/><path fill="#EA4335" d="M6 3h8l2 2v4H6z"/><path fill="#2684FC" d="M1 9h5v8H1z"/><path fill="white" d="M6 8h7v8H6z"/>',
   '<rect width="24" height="24" rx="7" fill="#FFF1DD"/><path d="M5 9Q5 7 7 7H14V17H7Q5 17 5 15Z" fill="#F16A26"/><path d="M15 10L20 7V17L15 14Z" fill="#E44224"/>',
   '<rect width="24" height="24" rx="7" fill="#367BF2"/><path fill="white" d="M4 8h8q2 0 2 2v6H6q-2 0-2-2zM15 10l5-3v10l-5-3z"/>'
  ].map(content=>`<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">${content}</svg>`);
