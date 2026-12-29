import json, tempfile, unittest
from model import calls, Path, np, signals, score, stamp

class Checks(unittest.TestCase):
    def test_tracker(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/'result.json'
            msg=dict(type='message',date_unixtime='1750000000',text=['THE SYSTEM SAID ',{'text':'sell crash 100'}])
            p.write_text(json.dumps(dict(name='Spike Empire Fx Channel',messages=[msg,msg,dict(msg,reply_to_message_id=1)])))
            self.assertEqual(calls(p),[(1750000000,'Crash 100 Index',-1,'original')])
            p.write_text('{"name":"other"}')
            with self.assertRaises(ValueError): calls(p)
    def test_timezone(self):
        self.assertEqual(stamp('1970-01-01 02:00'),0)
    def setUp(self):
        self.b=np.zeros(4000,dtype=[(x,'f8') for x in 'time open high low close spread'.split()])
        self.b['time']=np.arange(len(self.b))*60
        for name in ('open','close','high','low'): self.b[name]=100
        self.spec=(.01,.2,1,.5,.001)
    def test_two_sides(self):
        self.b['high'][50]=130
        self.b['low'][50]=70
        for side in (1,-1):
            self.assertEqual(score(self.b,50,side,self.spec)['exit'],'SL')
        self.assertEqual(score(self.b,50,-1,(.01,.1,22.986,1,.001))['status'],'over budget')
        self.assertEqual(score(self.b,3990,1,self.spec)['status'],'incomplete')
    def test_history(self):
        b=self.b
        b['close']+=np.sin(np.arange(len(b))*.18)+np.arange(len(b))*.001
        b['high']=b['close']+.25
        b['low']=b['close']-.25
        original=signals(b,1)
        b['close'][3000:]+=100
        self.assertEqual([x for x in original if x<=180000],[x for x in signals(b,1) if x<=180000])
if __name__=='__main__': unittest.main()
