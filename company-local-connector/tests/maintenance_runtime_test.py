import base64,hashlib,json,pathlib,sys,tempfile,unittest
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]/'windows'))
import acr_connector as core
import maintenance_runtime as runtime
class DiskRelayTest(unittest.TestCase):
 def fixture(self,kind='maint_write',code='03'):
  data=b'original evidence bytes';checksum=hashlib.sha256(data).hexdigest();fid='11111111-1111-4111-8111-111111111111'
  return data,{'id':'job','lease_id':'lease','kind':kind,'file_id':fid,'size':len(data),'checksum':checksum,'relative_path':f'ACR_Mantenciones/{code}/2026/12/{fid}/{checksum}/archivo.pdf'}
 def test_write_verified_read_and_immutable_retry(self):
  with tempfile.TemporaryDirectory() as root:
   data,job=self.fixture();uploaded=bytearray();ops=[]
   def call(name,args):
    self.assertEqual(name,'acr_maintenance_file_worker');op=args['p_op'];ops.append(op)
    if op=='download':return {'data':base64.b64encode(data[args['p_offset']:args['p_offset']+runtime.CHUNK]).decode()}
    if op=='upload':uploaded.extend(base64.b64decode(args['p_data']));return {}
    if op=='complete':self.assertEqual(bytes(uploaded),data);return {'verified':True}
    raise AssertionError(op)
   binding={'root_path':root,'connector_id':'cid','token':'fixture-not-real'}
   runtime.process(binding,job,call,core);path=core.target_file(root,job['relative_path']);self.assertEqual(path.read_bytes(),data)
   uploaded.clear();runtime.process(binding,job,call,core)
   job['kind']='maint_read';uploaded.clear();ops.clear();runtime.process(binding,job,call,core);self.assertNotIn('download',ops)
   path.write_bytes(b'different content')
   with self.assertRaises(ValueError):runtime.process(binding,job,call,core)
 def test_bad_path_and_file_identity_rejected_before_io(self):
  with tempfile.TemporaryDirectory() as root:
   binding={'root_path':root,'connector_id':'cid','token':'fixture'}
   data,job=self.fixture();job['relative_path']='../../other.pdf'
   with self.assertRaises(ValueError):runtime.process(binding,job,lambda *x:self.fail('No RPC expected'),core)
   data,job=self.fixture();job['file_id']='22222222-2222-4222-8222-222222222222'
   with self.assertRaises(ValueError):runtime.process(binding,job,lambda *x:self.fail('No RPC expected'),core)
 def test_wrong_download_never_marks_saved(self):
  with tempfile.TemporaryDirectory() as root:
   data,job=self.fixture();calls=[]
   def call(name,args):calls.append(args['p_op']);return {'data':base64.b64encode(b'x'*len(data)).decode()}
   with self.assertRaises(ValueError):runtime.process({'root_path':root,'connector_id':'cid','token':'fixture'},job,call,core)
   self.assertNotIn('complete',calls)
if __name__=='__main__':unittest.main()
