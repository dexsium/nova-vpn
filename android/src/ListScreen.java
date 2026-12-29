package io.github.dexsium.novavpn;
import android.view.*;
import android.widget.*;
final class ListScreen {
 static ListView attach(MainActivity a,int pinnedHeight){
  a.scroll.removeView(a.page);a.body.removeView(a.scroll);a.scroll=null;
  ListView list=new ListView(a);list.setDivider(null);list.setDividerHeight(0);list.setCacheColorHint(0);list.setVerticalScrollBarEnabled(false);list.setClipToPadding(false);list.setPadding(0,0,0,a.dp(24));
  FrameLayout.LayoutParams layout=new FrameLayout.LayoutParams(-1,-1);layout.topMargin=a.dp(44+pinnedHeight);a.body.addView(list,0,layout);
  list.addHeaderView(a.page,null,false);
  list.setOnScrollListener(new AbsListView.OnScrollListener(){public void onScrollStateChanged(AbsListView v,int state){}public void onScroll(AbsListView v,int first,int count,int total){
   boolean moved=first>0||v.getChildCount()>0&&v.getChildAt(0).getTop()<0;
   if(a.topFade!=null)a.topFade.setAlpha(moved?1:0);
   if(a.topBar!=null)a.topBar.setBackgroundColor(moved?0xed050815:0);
   if(a.compactHeading!=null)a.compactHeading.setAlpha(first>0||v.getChildCount()>0&&-v.getChildAt(0).getTop()>(a.largeHeading==null?a.dp(70):a.largeHeading.getBottom())?1:0);
  }});
  if(a.topFade!=null){FrameLayout.LayoutParams fade=(FrameLayout.LayoutParams)a.topFade.getLayoutParams();fade.topMargin=layout.topMargin;a.topFade.setLayoutParams(fade);}
  return list;
 }
}
