# dswindow.py <.DS_Store>: how Finder shows the disk image: a small window with the app on the left and Applications on the right.
import sys,os; sys.path.insert(0,os.environ['NOTCH_BUILD']+'/pyds')
from ds_store import DSStore
with DSStore.open(sys.argv[1],'w+') as d:
    d['.']['vSrn']=('long',1)
    d['.']['bwsp']={'ShowStatusBar':False,'WindowBounds':'{{420, 320}, {560, 360}}','ContainerShowSidebar':False,'PreviewPaneVisibility':False,'SidebarWidth':180,'ShowTabView':False,'ShowToolbar':False,'ShowPathbar':False,'ShowSidebar':False}
    d['.']['icvp']={'viewOptionsVersion':1,'backgroundType':0,'backgroundColorRed':1.0,'backgroundColorGreen':1.0,'backgroundColorBlue':1.0,'gridOffsetX':0.0,'gridOffsetY':0.0,'gridSpacing':100.0,'arrangeBy':'none','showIconPreview':True,'showItemInfo':False,'labelOnBottom':True,'textSize':13.0,'iconSize':128.0,'scrollPositionX':0.0,'scrollPositionY':0.0}
    d['.']['icvl']=(b'type',b'icnv')
    d['NotchIsland.app']['Iloc']=(150,150); d['Applications']['Iloc']=(410,150)
