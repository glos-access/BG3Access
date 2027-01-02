// Every call through a table of virtual functions in one source file, with the place in the table (libclang).
// Built and run over the whole port by virtual-calls.sh, compared with the game by virtual-calls.py.
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include <map>
extern "C" {
typedef void* CXIndex; typedef void* CXTranslationUnit; typedef void* CXFile;
struct CXCursor { int kind; int xdata; const void* data[3]; };
struct CXString { const void* data; unsigned flags; };
struct CXSourceLocation { const void* ptr[2]; unsigned i; };
struct CXType { int kind; void* data[2]; };
CXIndex clang_createIndex(int,int);
int clang_parseTranslationUnit2(CXIndex,const char*,const char*const*,int,void*,unsigned,unsigned,CXTranslationUnit*);
CXCursor clang_getTranslationUnitCursor(CXTranslationUnit);
typedef int (*Visitor)(CXCursor,CXCursor,void*);
unsigned clang_visitChildren(CXCursor,Visitor,void*);
CXCursor clang_getCursorReferenced(CXCursor); CXCursor clang_getCursorSemanticParent(CXCursor); CXCursor clang_getCanonicalCursor(CXCursor); CXCursor clang_getCursorDefinition(CXCursor);
CXCursor clang_getTypeDeclaration(CXType); CXType clang_getCursorType(CXCursor);
unsigned clang_CXXMethod_isVirtual(CXCursor); int clang_Cursor_isDynamicCall(CXCursor); int clang_Cursor_isNull(CXCursor); unsigned clang_equalCursors(CXCursor,CXCursor);
CXString clang_getCursorSpelling(CXCursor); const char* clang_getCString(CXString); void clang_disposeString(CXString); CXString clang_getCursorUSR(CXCursor); CXString clang_getTypeSpelling(CXType);
CXSourceLocation clang_getCursorLocation(CXCursor); void clang_getFileLocation(CXSourceLocation,CXFile*,unsigned*,unsigned*,unsigned*); CXString clang_getFileName(CXFile);
void clang_getOverriddenCursors(CXCursor,CXCursor**,unsigned*); void clang_disposeOverriddenCursors(CXCursor*);
unsigned clang_getNumDiagnostics(CXTranslationUnit); void* clang_getDiagnostic(CXTranslationUnit,unsigned); int clang_getDiagnosticSeverity(void*); CXString clang_getDiagnosticSpelling(void*);
}
static std::string S(CXString s){ auto c=clang_getCString(s); std::string r=c?c:""; clang_disposeString(s); return r; }
static std::string file(CXCursor c,unsigned* line){ CXFile f{}; unsigned co,of; clang_getFileLocation(clang_getCursorLocation(c),&f,line,&co,&of); return f?S(clang_getFileName(f)):""; }
static std::string full(CXCursor c){ std::string r; while(!clang_Cursor_isNull(c)&&c.kind!=350&&c.kind!=300){ auto n=S(clang_getCursorSpelling(c)); if(!n.empty()) r=r.empty()?n:n+"::"+r; auto p=clang_getCursorSemanticParent(c); if(clang_equalCursors(p,c)) break; c=p; } return r; }
struct Slots { std::vector<std::string> usr,name; };
static std::map<std::string,Slots> cache;
static CXCursor rootMethod(CXCursor m){ for(;;){ CXCursor* o{}; unsigned n{}; clang_getOverriddenCursors(m,&o,&n); if(!n) return m; m=o[0]; clang_disposeOverriddenCursors(o);} }
static Slots const& slots(CXCursor cls){ cls=clang_getCursorDefinition(cls); auto u=S(clang_getCursorUSR(cls)); auto it=cache.find(u); if(it!=cache.end()) return it->second;
  struct D { std::vector<CXCursor> bases,methods; } d;
  clang_visitChildren(cls,[](CXCursor c,CXCursor,void* p){ auto d=(D*)p; if(c.kind==44) d->bases.push_back(c); if((c.kind==21||c.kind==25)&&clang_CXXMethod_isVirtual(c)) d->methods.push_back(c); return 1; },&d);
  Slots s; for(auto& b:d.bases){ auto t=clang_getTypeDeclaration(clang_getCursorType(b)); if(t.kind==2||t.kind==4||t.kind==31||t.kind==32||t.kind==0||1){ auto def=clang_getCursorDefinition(t); if(!clang_Cursor_isNull(def)){ auto const& bs=slots(def); if(!bs.name.empty()){ s=bs; break; } } } }
  for(auto& m:d.methods){ CXCursor* o{}; unsigned n{}; clang_getOverriddenCursors(m,&o,&n); clang_disposeOverriddenCursors(o); auto nm=S(clang_getCursorSpelling(m));
    if(m.kind==25){ bool has=false; for(auto& x:s.name) has|=x[0]=='~'; if(has) continue; s.usr.push_back("~");s.name.push_back("~"+nm);s.usr.push_back("~");s.name.push_back("~"+nm); continue; }
    if(n) { bool found=false; auto r=S(clang_getCursorUSR(rootMethod(m))); for(auto& x:s.usr) found|=x==r; if(found) continue; }
    s.usr.push_back(S(clang_getCursorUSR(m))); s.name.push_back(nm); }
  return cache[u]=s; }
static std::string const port=std::string(getenv("PORT")?getenv("PORT"):"")+"/"; // the port's folder; what lies outside is not looked at
static int visit(CXCursor c,CXCursor,void* top){ unsigned line{};
  if(top){ auto f=file(c,&line); if(f.rfind(port,0)!=0) return 1; }
  if(c.kind==103&&clang_Cursor_isDynamicCall(c)){ auto m=clang_getCursorReferenced(c); if(!clang_Cursor_isNull(m)&&clang_CXXMethod_isVirtual(m)){ auto cls=clang_getCursorSemanticParent(m); auto f=file(c,&line); auto r=S(clang_getCursorUSR(rootMethod(m))); auto const& s=slots(cls); int k=-1; for(size_t i=0;i<s.usr.size();i++) if(s.usr[i]==r) k=(int)i;
      bool ours=f.rfind(port,0)==0; printf("%s|%s|%d|%s:%u\n",full(cls).c_str(),S(clang_getCursorSpelling(m)).c_str(),k,ours?f.c_str()+port.size():f.c_str(),line); } }
  clang_visitChildren(c,visit,nullptr); return 1; }
int main(int n,char** v){ auto i=clang_createIndex(0,0); CXTranslationUnit t{}; int e=clang_parseTranslationUnit2(i,v[1],v+2,n-2,nullptr,0,0,&t); if(e||!t){ fprintf(stderr,"parse error %d\n",e); return 1; }
  unsigned bad=0; for(unsigned k=0;k<clang_getNumDiagnostics(t);k++){ auto d=clang_getDiagnostic(t,k); if(clang_getDiagnosticSeverity(d)>=3){ if(!bad++) fprintf(stderr,"%s: %s\n",v[1],S(clang_getDiagnosticSpelling(d)).c_str()); } } if(bad) fprintf(stderr,"%u errors in %s\n",bad,v[1]);
  clang_visitChildren(clang_getTranslationUnitCursor(t),visit,(void*)1); }
