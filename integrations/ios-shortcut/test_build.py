"""Offline checks for the release shortcuts."""
import plistlib
import itertools
import build as spec
import re
import json
import unittest
from build import build, PREFIX, PROVIDERS, MINUTES_PATTERN, preference_pattern, SENSITIVE_PATTERN, OTP_LABEL, DATE_PAIR, STAMP, API_ERRORS, TEST_PAIR, EVENT_JSON


class WorkflowTests(unittest.TestCase):
    def test_onboarding(self):
        for flags in ({},{'launcher':True}):
            actions=build(**flags)['WFWorkflowActions']
            kinds=[x['WFWorkflowActionIdentifier'][len(PREFIX):] for x in actions]
            params=[x['WFWorkflowActionParameters'] for x in actions]
            def pos(label):
                return next(i for i,v in enumerate(params) if v.get('CustomOutputName')==label)
            order=['欢迎使用','选定模型','首次发送选择','暂不授权','有效发送方式','首次密钥选择','密钥方式','暂不配置','完成密钥选择','偏好内容','保存偏好','首次核对提示']
            indexes=list(map(pos,order))
            self.assertEqual(indexes,sorted(indexes))
            for n in ('暂不授权','暂不配置'):
                i=pos(n)
                self.assertEqual(kinds[i:i+4],['text.match','conditional','exit','conditional'])
                self.assertEqual(params[i]['WFMatchTextPattern'],'^stop$')
            self.assertIn('1/3',str(params[pos('欢迎使用')]))
            menus=[p for p in params if '暂不设置' in p.get('WFMenuItems',[])]
            self.assertEqual(len(menus),2)
            for i,menu in enumerate(menus,2):
                prompt=menu['WFMenuPrompt']['Value']
                self.assertIn(str(i)+'/3',prompt['string'])
                self.assertIn('模型',[v['OutputName'] for v in prompt['attachmentsByRange'].values()])
            self.assertIn('当前时间',menus[0]['WFMenuPrompt']['Value']['string'])
            self.assertIn('明文',menus[1]['WFMenuPrompt']['Value']['string'])
            self.assertEqual(menus[0]['WFMenuItems'][0],'先核对或编辑原文，再发送')
            self.assertNotIn('setclipboard',kinds)
            self.assertEqual(sum(p.get('WFFileDestinationPath')=='Tocal-preferences-v2.txt' and p.get('CustomOutputName')=='保存偏好' for p in params),1)
            final=next(i for i,p in enumerate(params) if p.get('WFAlertActionTitle')=='试试第一条日程')
            self.assertEqual(kinds[final+1],'exit')
            self.assertFalse(set(kinds[pos('首次核对提示'):final]) & {'downloadurl','getclipboard','addnewevent'})

    def test_settings(self):
        actions = build(launcher=True)['WFWorkflowActions']
        names = [a['WFWorkflowActionIdentifier'][len(PREFIX):] for a in actions]
        self.assertTrue(set(names).isdisjoint({'getclipboard','takescreenshot','downloadurl','addnewevent'}))
        self.assertIn('choosefrommenu',names)
        commands=[]
        for a in actions:
            if a['WFWorkflowActionIdentifier'] != PREFIX+'runworkflow':
                continue
            run=a['WFWorkflowActionParameters']
            self.assertEqual(run['WFWorkflow']['workflowName'],build()['WFWorkflowName'])
            token=next(x['WFWorkflowActionParameters'] for x in actions
                       if x['WFWorkflowActionParameters'].get('UUID')==run['WFInput']['Value']['OutputUUID'])
            commands.append(token['WFTextActionText']['Value']['string'])
        self.assertCountEqual(commands,['Tocal 检查更新','Tocal 测试连接'])

    def test_updates(self):
        for current in ['0.0.0','1.0.0','1.9.9','2.10.13','99.10.9999','9999.9999.9999']:
            regex=spec.newer_pattern(current).replace(r'\z',r'\Z')
            for other in ['0.0.1','1.0.0','1.10.0','1.9.10','2.10.12','2.10.14','100.0.0',current]:
                self.assertEqual(bool(re.fullmatch(regex,other)),tuple(map(int,other.split('.')))>tuple(map(int,current.split('.'))))
            for bad in ['https://example.org','01.1.1','2.0.0-beta','3.0.0/../','9.0.0\n','9.0.0?token']:
                self.assertNotRegex(bad,regex)
        actions=build()['WFWorkflowActions']
        gets=[a['WFWorkflowActionParameters'] for a in actions if a['WFWorkflowActionParameters'].get('WFHTTPMethod')=='GET']
        self.assertEqual(len(gets),2)
        for get in gets:
            self.assertEqual(get['WFURL'],spec.text(spec.RELEASE_ROOT+'components.txt'))
            self.assertNotIn('WFHTTPHeaders',get)
            self.assertNotIn('OutputUUID',str(get))

    def test_registered_comparison(self):
        regex=re.compile(spec.NEWER_REGISTERED.replace(r'\z',r'\Z'))
        values=[0,1,2,9,10,11,19,20,99,100,101,110,999,1000,1001,1999,2000,9999]
        for x,y in itertools.product(values,repeat=2):
            for left,right in [((x,99,100),(y,1,999)),((10,x,8),(10,y,3)),((10,20,x),(10,20,y))]:
                pair='|'.join('.'.join(map(str,v)) for v in (left,right))
                self.assertEqual(bool(regex.search(pair)),left<right,pair)

    def test_receipt_recheck(self):
        params=[a['WFWorkflowActionParameters'] for a in build()['WFWorkflowActions']]
        for component,path in spec.VERSION_FILES.items():
            self.assertEqual(sum(p.get('WFGetFilePath')==path for p in params),4)
            self.assertEqual(sum(p.get('CustomOutputName')==component+'复核状态' for p in params),2)
        menus=[p['WFMenuItems'] for p in params if '手动更新旧版' in p.get('WFMenuItems',[])]
        self.assertEqual(menus,[['保留并继续','手动更新旧版','结束检查']]*4)

    def test_component_protocol(self):
        def matches(regex,value):
            return bool(re.search(regex.replace(r'\z',r'\Z'),value))
        body=spec.manifest_text().strip()
        self.assertTrue(matches(spec.MANIFEST_PATTERN,body))
        for bad in [body+'\nmain=9.0.0',body+'|https://example.org',body[:-1],body.replace('undo=', 'other='),body.replace('settings=', 'settings=0')]:
            self.assertFalse(matches(spec.MANIFEST_PATTERN,bad))
        for key in spec.VERSION_FILES:
            line=key+'=1.10.0|1.1.0|1.9.9'
            for v,expected in [('1.10.0','same'),('1.1.0','update'),('1.9.9','update'),('1.11.0','other'),('0.9.9','other')]:
                pair=v+'|'+line
                self.assertEqual(matches(spec.SAME_PATTERN,pair),expected=='same')
                self.assertEqual(matches(spec.UPGRADE_PATTERN,pair),expected=='update')
            for v in spec.PREVIOUS[key]:
                self.assertLess(tuple(map(int,v.split('.'))),tuple(map(int,spec.VERSIONS[key].split('.'))))
        self.assertEqual(list(spec.COMPONENTS)[-1],'main')
        self.assertEqual(spec.VERSIONS['main'],spec.VERSION)

    def test_update_privacy_and_order(self):
        actions=build()['WFWorkflowActions']
        urls=[spec.RELEASE_ROOT+spec.quote(c+'.shortcut') for c in spec.COMPONENTS.values() if c!=spec.CONNECTION_NAME]
        first=next(i for i,x in enumerate(actions) if x['WFWorkflowActionParameters'].get('CustomOutputName')=='公开版本')
        last=next(i for i,x in enumerate(actions) if x['WFWorkflowActionParameters'].get('WFAlertActionTitle')=='检查结束')
        section=actions[first:last+1]
        kinds=[a['WFWorkflowActionIdentifier'][len(PREFIX):] for a in section]
        self.assertFalse(set(kinds)&{'getclipboard','runworkflow','documentpicker.save','removeevents','addnewevent'})
        self.assertEqual(kinds.count('getmyworkflows'),1)
        self.assertEqual(kinds.count('downloadurl'),1)
        self.assertEqual(kinds.count('waittoreturn'),2)
        self.assertEqual([a['WFWorkflowActionParameters']['WFInput'] for a in section if a['WFWorkflowActionIdentifier']==PREFIX+'openurl'],urls)
        for a in section:
            if a['WFWorkflowActionIdentifier']==PREFIX+'properties.workflow':
                self.assertEqual(a['WFWorkflowActionParameters']['WFContentItemPropertyName'],'Name')
        for component,flags in [('settings',{'launcher':True}),('undo',{'undo':True})]:
            params=[x['WFWorkflowActionParameters'] for x in build(**flags)['WFWorkflowActions']]
            marker=next(p for p in params if p.get('WFFileDestinationPath')==spec.VERSION_FILES[component])
            value=next(p for p in params if p.get('UUID')==marker['WFInput']['Value']['OutputUUID'])
            self.assertEqual(value['WFTextActionText'],spec.text(spec.VERSIONS[component]))
            self.assertNotIn('OutputUUID',str(value))
            self.assertEqual(params[0]['WFGetFilePath'],spec.VERSION_FILES[component])

    def test_update_key_guard(self):
        actions=build()['WFWorkflowActions']
        p=[x['WFWorkflowActionParameters'] for x in actions]
        ids=[a['WFWorkflowActionIdentifier'][len(PREFIX):] for a in actions]
        def find(name):
            return [i for i,v in enumerate(p) if v.get('CustomOutputName')==name]
        secrets={p[find(name+' 密钥')[0]]['UUID'] for name in PROVIDERS}
        for start,end in zip(find('公开版本'),find('main安装选择')):
            menus=[i for i in range(start,end) if '保留当前版本' in p[i].get('WFMenuItems',[])]
            self.assertEqual(len(menus),1)
            prompt=p[menus[0]]
            self.assertEqual(prompt['WFMenuItems'],['保留当前版本','查看迁移步骤','已另存全部密钥，继续'])
            self.assertEqual([x['OutputName'] for x in prompt['WFMenuPrompt']['Value']['attachmentsByRange'].values()],['服务商清单'])
            matches=[]
            for i in range(start,end):
                if any(key in str(p[i]) for key in secrets):
                    self.assertEqual(ids[i],'text.match')
                    self.assertEqual(p[i]['WFMatchTextPattern'],r'\S')
                    matches.append(p[i]['CustomOutputName'])
            self.assertCountEqual(matches,[name+'已配置' for name in PROVIDERS])
            guard=next(i for i in find('确认全部备份') if start<i<end)
            self.assertEqual(p[guard+1]['WFCondition'],101)
            self.assertEqual(ids[guard+2],'exit')
        self.assertEqual(len(find('确认全部备份')),2)

    def test_connection_install_is_opt_in(self):
        for flags in ({},{'launcher':True}):
            actions=build(**flags)['WFWorkflowActions']
            params=[a['WFWorkflowActionParameters'] for a in actions]
            installs=[i for i,p in enumerate(params) if p.get('WFInput')==spec.RELEASE_ROOT+spec.quote(spec.CONNECTION_NAME+'.shortcut')]
            self.assertEqual(len(installs),2)
            for i in installs:
                self.assertEqual(params[i-2]['CustomOutputName'],'允许首次安装')
                self.assertEqual(params[i-1]['WFControlFlowMode'],0)
                self.assertTrue(any(x.get('WFMenuItems')==['返回','首次安装模型连接'] for x in params[i-16:i]))
            self.assertTrue(any('独立模型连接 · 更新时保留' in p.get('WFMenuItems',[]) and '每次输入，不写入指令' in p.get('WFMenuItems',[]) for p in params))

    def test_independent_connection(self):
        a=build(connection=True)['WFWorkflowActions']
        params=[x['WFWorkflowActionParameters'] for x in a]
        named={p.get('CustomOutputName'):p for p in params}
        names=[x['WFWorkflowActionIdentifier'][len(PREFIX):] for x in a]
        self.assertFalse(set(names)&{'getclipboard','setclipboard','runworkflow','openurl','addnewevent'})
        self.assertEqual(names.count('downloadurl'),1)
        for label in ('独立连接','同一模型','本机敏感检查','连接自检'):
            self.assertLess(params.index(named[label]),names.index('downloadurl'))
        for provider in PROVIDERS:
            self.assertEqual(named[provider+' 密钥']['WFTextActionText'],'')
        for n,p in zip(names,params):
            if n=='documentpicker.save':
                self.assertEqual(p['WFFileDestinationPath'],spec.CONNECTION_FILE)
                self.assertEqual(p['WFInput']['Value']['OutputName'],'连接开关')
            if n=='output':
                self.assertEqual(p['WFOutput']['WFSerializationType'],'WFTextTokenString')
                refs=list(p['WFOutput']['Value']['attachmentsByRange'].values())
                self.assertEqual(len(refs),1)
                self.assertIn(refs[0]['OutputName'],['离线状态','模型响应'])
        self.assertNotIn('清理密钥',str(named['模型响应']['WFJSONValues']))
        self.assertIn('清理密钥',str(named['模型响应']['WFHTTPHeaders']))

    def test_key_isolation(self):
        flow = build()
        self.assertFalse(flow['WFWorkflowImportQuestions'])
        actions = flow['WFWorkflowActions'] + build(launcher=True)['WFWorkflowActions']
        named = {p['CustomOutputName']: p for p in
                 (a['WFWorkflowActionParameters'] for a in actions) if 'CustomOutputName' in p}
        for provider in PROVIDERS:
            self.assertEqual(named[provider+' 密钥']['WFTextActionText'], '')
        self.assertEqual(named['模型偏好']['WFGetFilePath'],named['保存偏好']['WFFileDestinationPath'])
        self.assertEqual(named['保存偏好']['WFInput']['Value']['OutputUUID'],named['偏好内容']['UUID'])
        parts = named['偏好内容']['WFTextActionText']['Value']['attachmentsByRange']
        self.assertEqual({v['OutputName'] for v in parts.values()}, {'模型','默认提醒','发送偏好','写入选项'})
        writes = [a['WFWorkflowActionParameters'] for a in actions
                  if a['WFWorkflowActionIdentifier']==PREFIX+'documentpicker.save']
        self.assertEqual({w['WFInput']['Value']['OutputName'] for w in writes if w['WFFileDestinationPath'] != spec.UNDO_FILE},{'偏好内容','未配置标记','连接开关','settings登记值'})
        self.assertEqual(named['未配置标记']['WFTextActionText']['Value']['string'],'reset')
        self.assertEqual(named['重置偏好']['WFFileDestinationPath'],named['保存偏好']['WFFileDestinationPath'])
        for provider in PROVIDERS:
            self.assertNotIn('WFAskActionDefaultAnswer',named[provider+' 单次密钥'])
        request = named['模型响应']
        self.assertNotIn('清理密钥',str(request['WFJSONValues']))
        self.assertIn('清理密钥',str(request['WFHTTPHeaders']))

    def test_stable_release_names(self):
        for options,name in [({},'Tocal 日程'),({'launcher':True},'Tocal 偏好设置'),({'undo':True},'Tocal 撤销')]:
            workflow=build(**options)
            self.assertEqual(workflow['WFWorkflowName'],name)
            self.assertNotRegex(str(workflow),r'Tocal (日程|偏好设置|撤销) [0-9]')
            for action in workflow['WFWorkflowActions']:
                if action['WFWorkflowActionIdentifier']==PREFIX+'runworkflow':
                    params=action['WFWorkflowActionParameters']
                    self.assertIn(params['WFWorkflowName'],['Tocal 日程','Tocal 模型连接'])
                    self.assertEqual(params['WFWorkflow']['workflowName'],params['WFWorkflowName'])
        check=next(a['WFWorkflowActionParameters'] for a in build()['WFWorkflowActions']
                   if a['WFWorkflowActionParameters'].get('WFAlertActionTitle')=='Tocal 日程 · 本机自检')
        self.assertIn(spec.VERSION,str(check['WFAlertActionMessage']))

    def test_standalone_setup(self):
        from urllib.parse import unquote
        flow=build()
        self.assertEqual(flow['WFWorkflowName'],'Tocal 日程')
        a=flow['WFWorkflowActions']
        names=[x['WFWorkflowActionIdentifier'][len(PREFIX):] for x in a]
        p=[x['WFWorkflowActionParameters'] for x in a]
        pos=lambda label:next(i for i,x in enumerate(p) if x.get('CustomOutputName')==label)
        self.assertEqual(names.count('runworkflow'),3)
        retry = p[(len(names)-1-names[::-1].index('runworkflow'))]
        self.assertTrue(retry['WFWorkflow']['isSelf'])
        self.assertEqual(retry['WFInput']['Value']['OutputUUID'],p[pos('待编辑原文')]['UUID'])
        self.assertLess(pos('尚未写入'),(len(names)-1-names[::-1].index('runworkflow')))
        self.assertEqual(names[(len(names)-1-names[::-1].index('runworkflow'))+1],'exit')
        self.assertLess(pos('首次设置'),names.index('getclipboard'))
        self.assertLess(pos('设置模式'),pos('选定模型'))
        self.assertLess(pos('保存偏好'),pos('执行内容'))
        self.assertLess(pos('执行内容'),pos('模型响应'))
        self.assertEqual(names.count('downloadurl'),3)
        self.assertEqual(names.count('getclipboard'),1)
        self.assertEqual(p[pos('不额外提醒')]['WFTextActionText']['Value']['string'],'-1')
        for item in a:
            if item['WFWorkflowActionIdentifier']==PREFIX+'openurl':
                self.assertIn(unquote(item['WFWorkflowActionParameters']['WFInput']),['shortcuts://open-shortcut?name='+spec.MAIN_NAME,'shortcuts://open-shortcut?name='+spec.CONNECTION_NAME,*[spec.RELEASE_ROOT+t+'.shortcut' for t in spec.COMPONENTS.values()]])
        self.assertEqual(build(launcher=True)['WFWorkflowName'],'Tocal 偏好设置')
        self.assertEqual(build(undo=True)['WFWorkflowName'],'Tocal 撤销')

    def test_undo_record(self):
        pattern=spec.UNDO_PATTERN.replace(r'\z',r'\Z')
        row='2026-12-15 15:00|'+'b'*64
        for sample in [row,row+'\n'+row.replace('15:00','16:00')]:
            self.assertRegex(sample,pattern)
        for sample in ['',row+'\n',row[:-1],row.replace('12-15','02-30'),'done','unavailable',row+'\ntext']:
            self.assertNotRegex(sample,pattern)
        actions=build()['WFWorkflowActions']+build(launcher=True)['WFWorkflowActions']
        writes=[a['WFWorkflowActionParameters'] for a in actions if a['WFWorkflowActionIdentifier']==PREFIX+'documentpicker.save']
        self.assertEqual({w['WFFileDestinationPath'] for w in writes},{spec.UNDO_FILE,'Tocal-preferences-v2.txt',spec.CONNECTION_FILE,spec.VERSION_FILES['settings']})
        self.assertEqual({w['WFInput']['Value']['OutputName'] for w in writes if w['WFFileDestinationPath']==spec.UNDO_FILE},
                         {'本批撤销记录','已撤销标记','启用标记','停用标记'})
        for a in actions:
            p=a['WFWorkflowActionParameters']
            if p.get('CustomOutputName')=='撤销条目':
                inputs=p['WFTextActionText']['Value']['attachmentsByRange']
                self.assertEqual([v['OutputName'] for v in inputs.values()][-1],'日程摘要值')
                self.assertEqual(len(inputs),2)

    def test_default_add_has_no_file_writes(self):
        pattern=spec.UNDO_ENABLED.replace(r'\z',r'\Z')
        for value in ('','disabled','false','enabled\n','unknown','1','2026-12-20 15:00|broken'):
            self.assertNotRegex(value,pattern)
        for value in ('enabled','done','2026-12-20 15:00|'+'a'*64):
            self.assertRegex(value,pattern)
        for options in ({},{'custom':True}):
            stack=[]
            saves=[]
            for a in build(**options)['WFWorkflowActions']:
                p=a['WFWorkflowActionParameters']
                mode=p.get('WFControlFlowMode')
                if mode==0:
                    stack.append(p.get('WFInput',{}).get('Variable',{}).get('Value',{}).get('OutputName'))
                if mode==2:
                    stack.pop()
                if a['WFWorkflowActionIdentifier']==PREFIX+'documentpicker.save' and '设置模式' not in stack:
                    self.assertIn('允许保存撤销记录',stack)
                    saves.append(p['CustomOutputName'])
            self.assertEqual(saves,[] if options else ['更新撤销记录'])

    def test_control_center_undo(self):
        flow=build(undo=True)
        self.assertEqual(flow['WFWorkflowName'],spec.UNDO_NAME)
        self.assertFalse(flow['WFWorkflowImportQuestions'])
        a=flow['WFWorkflowActions']
        names=[x['WFWorkflowActionIdentifier'][len(PREFIX):] for x in a]
        self.assertFalse(set(names) & {'runworkflow','openurl','getclipboard','downloadurl','addnewevent','ask'})
        for op,field in [('documentpicker.open','WFGetFilePath'),('documentpicker.save','WFFileDestinationPath')]:
            self.assertEqual([x['WFWorkflowActionParameters'][field] for x in a if x['WFWorkflowActionIdentifier']==PREFIX+op],
                             [spec.VERSION_FILES['undo'],spec.UNDO_FILE])
        self.assertEqual(names.count('removeevents'),1)
        i=names.index('removeevents')
        self.assertEqual(a[i-2]['WFWorkflowActionParameters']['CustomOutputName'],'明确删除')
        self.assertEqual(a[i-1]['WFWorkflowActionParameters']['WFCondition'],100)
        self.assertEqual(a[i]['WFWorkflowActionParameters']['WFInputEvents']['Value']['OutputName'],'已核对批次')
        self.assertFalse(a[i]['WFWorkflowActionParameters']['WFCalendarIncludeFutureEvents'])
        self.assertLess(i,len(names)-1-names[::-1].index('documentpicker.save'))

    def test_undo_confirmation(self):
        main=build()['WFWorkflowActions']
        remove=next(i for i,x in enumerate(main) if x['WFWorkflowActionIdentifier']==PREFIX+'removeevents')
        self.assertEqual(main[remove-2]['WFWorkflowActionParameters']['CustomOutputName'],'明确删除')
        self.assertFalse(main[remove]['WFWorkflowActionParameters']['WFCalendarIncludeFutureEvents'])
        a=build(launcher=True)['WFWorkflowActions']
        p=[x['WFWorkflowActionParameters'] for x in a]
        names=[x['WFWorkflowActionIdentifier'][len(PREFIX):] for x in a]
        pos=lambda label:next(i for i,x in enumerate(p) if x.get('CustomOutputName')==label)
        self.assertEqual(names.count('removeevents'),1)
        i=names.index('removeevents')
        self.assertFalse(p[i]['WFCalendarIncludeFutureEvents'])
        self.assertEqual(p[i]['WFInputEvents']['Value']['OutputUUID'],p[pos('已核对批次')]['UUID'])
        self.assertEqual(i,pos('明确删除')+2)
        self.assertEqual(p[i-1]['WFCondition'],100)
        self.assertEqual(p[i-1]['WFInput']['Variable']['Value']['OutputUUID'],p[pos('明确删除')]['UUID'])
        self.assertLess(pos('记录格式'),pos('候选日程'))
        self.assertLess(pos('唯一匹配'),pos('撤销预览'))
        self.assertLess(pos('撤销选择'),i)
        self.assertLess(i,pos('清除撤销记录'))

    def test_provider_routing(self):
        expected={
            'api.deepseek.com': ['deepseek-flash','deepseek-v4-pro'],
            'dashscope.aliyuncs.com': ['qwen3.8-flash','qwen3.8-max'],
            'api.moonshot.cn': ['kimi-k3.1-pro','kimi-k3.1-pro-highspeed'],
            'open.bigmodel.cn': ['glm-5.3-flash','glm-5.4'],
            'api.openai.com': ['gpt-6.2-sol','gpt-6.3-astra'],
            'generativelanguage.googleapis.com': ['gemini-4-hydrogen','gemini-4-neon'],
        }
        main=[a['WFWorkflowActionParameters'] for a in build()['WFWorkflowActions']]
        settings=[a['WFWorkflowActionParameters'] for a in build(launcher=True)['WFWorkflowActions']]
        named={p.get('CustomOutputName'):p for p in main}
        self.assertEqual(len(PROVIDERS),len(expected))
        ids=set()
        for provider,(base,options) in PROVIDERS.items():
            self.assertTrue(base.startswith('https://'))
            host=base.split('/')[2]
            self.assertEqual(list(options.values()),expected[host])
            self.assertFalse(ids.intersection(options.values()))
            ids.update(options.values())
            self.assertEqual(named[provider+' 地址']['WFTextActionText']['Value']['string'],base+'/chat/completions')
            self.assertEqual(named[provider+' 地址匹配']['WFMatchTextPattern'],spec.allowed(options.values()))
            self.assertEqual(named[provider+' 密钥匹配']['WFMatchTextPattern'],spec.allowed(options.values()))
            parts=named[provider+' 凭据']['WFTextActionText']['Value']['attachmentsByRange']
            self.assertEqual([v['OutputUUID'] for v in parts.values()],[named[provider+' 密钥']['UUID']])
            displays=[p['WFTextActionText']['Value']['string'] for p in settings if p.get('CustomOutputName')==provider+' 服务信息']
            self.assertEqual(displays,[provider+'  ·  '+host]*2)
            self.assertTrue(any(p.get('WFMenuItems')==list(options) and host in p['WFMenuPrompt'] for p in settings))
        self.assertEqual(ids,{p['WFTextActionText']['Value']['string'] for p in settings if p.get('CustomOutputName')=='模型选项'})
        for old in ['deepseek-v4-flash','deepseek-chat','gpt-5','ds-flash','glm-5.4|https://example.org']:
            self.assertNotRegex(old+'|15|p1-fast',preference_pattern(True).replace(r'\z',r'\Z'))

    def test_preferences(self):
        # Apple's ICU and Python before 3.14 use different strict end anchors.
        def match(pattern, value):
            return re.search(pattern.replace(r'\z',r'\Z'),value)
        for _, models in PROVIDERS.values():
            for model in models.values():
                for minutes in ('-1','0','15','9999'):
                    for mode in ('', 'clipboard', 'screen', 'ask','p1-fast','p1-review'):
                        state = f'{model}|{minutes}' + ('|'+mode if mode else '')
                        self.assertTrue(match(preference_pattern(),state))
                        self.assertEqual(match(MINUTES_PATTERN,state)[0],minutes)
                        self.assertEqual(bool(match(preference_pattern(True),state)),mode.startswith('p1-'))
        for malformed in ('unknown|15|screen','deepseek-flash|15|camera',
                          'deepseek-flash|-2|screen','deepseek-flash|0|screen\n',
                          'deepseek-flash|15|ask|screen'):
            self.assertFalse(match(preference_pattern(),malformed))

    def test_sensitive_content(self):
        cases = ['验证码 123456','s\u200bk-FAKETESTTEST123','password: demo',
                 'Bearer synthetic123','1234 5678 9000 0000','OTP 987654',
                 '123456 is your verification code','私钥：example',
                 '-----BEGIN PRIVATE KEY-----','密码为 demo','邮箱验证码 １２３４５６']
        normal = ['周五上午讨论密码安全培训','明天下午三点，带预算表',
                  '2032-03-04 15:00 - 16:00','Tocal 测试连接','电话 13800000000']
        actions = build()['WFWorkflowActions']
        rule = next(p['WFReplaceTextFind'] for p in
                    (a['WFWorkflowActionParameters'] for a in actions)
                    if p.get('CustomOutputName')=='本机检查文本')
        for value in cases + normal:
            self.assertEqual(bool(re.search(SENSITIVE_PATTERN,re.sub(rule,'',value))), value in cases)

    def test_otp_and_date_guards(self):
        for value in ('明天下午三点开产品评审会，测试验证码为 123456。',
                      '验 证\n码', '驗證碼', '动态密码', 'Verification code'):
            self.assertTrue(re.search(OTP_LABEL, re.sub(r'\s','',value)))
        actions = build()['WFWorkflowActions']
        params = [a['WFWorkflowActionParameters'] for a in actions]
        def pos(label):
            return next(i for i,p in enumerate(params) if p.get('CustomOutputName')==label)
        for label in ('验证码标签','本机敏感检查','自检命令'):
            self.assertLess(pos(label),pos('模型响应'))
            if label!='自检命令': self.assertEqual(actions[pos(label)+3]['WFWorkflowActionIdentifier'],PREFIX+'exit')
            else: self.assertTrue(any(x['WFWorkflowActionIdentifier']==PREFIX+'exit' for x in actions[pos(label):pos('更新命令')]))
        for label in ('年份一致','日期一致'):
            self.assertLess(pos(label),pos('日程预览'))
            if label!='自检命令': self.assertEqual(actions[pos(label)+3]['WFWorkflowActionIdentifier'],PREFIX+'exit')
            else: self.assertTrue(any(x['WFWorkflowActionIdentifier']==PREFIX+'exit' for x in actions[pos(label):pos('更新命令')]))
        year_rule=params[pos('年份一致')]['WFMatchTextPattern']
        for rule,value,ok in [
            (year_rule,'2026|2026-12-15|2026-12-16|2025-01-01 15:00',False),
            (year_rule,'2026|2027-01-01|2027-01-02|2027-01-01 15:00',True),
            (DATE_PAIR,'2026-12-15|2026-12-14 15:00',False),
            (DATE_PAIR,'2026-12-15|2026-12-15 15:00',True),
            (STAMP,'2026-12-15 25:00',False),
            (STAMP,'2026-12-15 15:00',True)]:
            self.assertEqual(bool(re.search(rule.replace(r'\z',r'\Z'),value)),ok)
        for name in ('今天','明天','后天','本地时间'):
            self.assertIn(name,str(params[pos('模型响应')]['WFJSONValues']))

    def test_error_classification(self):
        samples = {
            'K01':['401 Unauthorized','InvalidApiKey','api_key_invalid','authentication_error'],
            'B01':['insufficient_quota 429','402 Insufficient Balance','Arrearage'],
            'P01':['PERMISSION_DENIED','403 Forbidden'],
            'M01':['model_not_found','Model does not exist','模型已下线'],
            'L01':['rate_limit_exceeded','429 RESOURCE_EXHAUSTED','Too many requests'],
            'R04':['invalid_request_error','422 Invalid Json'],
            'S01':['service_unavailable','503 overloaded','server_error'],
            None:['unexpected failure']
        }
        for expected,examples in samples.items():
            for error in examples:
                code = next((tag for tag,pattern,*_ in API_ERRORS if re.search(pattern,error,re.I)),None)
                self.assertEqual(expected,code,error)

    def test_reply_contract(self):
        # ICU uses possessive quantifiers. Older Python needs non-possessive equivalents.
        pattern=EVENT_JSON.replace(r'\z',r'\Z').replace('++','+').replace('*+','*')
        record = dict(title='开会', notes='line\n"quoted" \\ sample',location='三楼')
        for data in [[],[record],[record,record]]:
            self.assertRegex(json.dumps({'events':data}),pattern)
        for invalid in ['{"events": [', '文字', '{"events":null}', '{"events": [1]}',
                        '{"events":[{"title":"abc",}]}','{"events":[{"extra":null}]}']:
            self.assertNotRegex(invalid,pattern)
        for stamp,ok in [('2000-02-29',True),('2028-02-29',True),('2025-02-29',False),
                         ('2100-02-29',False),('2026-04-31',False),('2026-12-31',True)]:
            self.assertEqual(bool(re.search(STAMP.replace(r'\z',r'\Z'),stamp+' 15:15')),ok)

    def test_connection_isolation(self):
        actions=build()['WFWorkflowActions']
        params=[a['WFWorkflowActionParameters'] for a in actions]
        def pos(name):
            return next(i for i,x in enumerate(params) if x.get('CustomOutputName')==name)
        success=next(i for i,x in enumerate(params) if x.get('WFAlertActionTitle')=='连接测试通过')
        self.assertEqual(actions[success+1]['WFWorkflowActionIdentifier'],PREFIX+'exit')
        self.assertLess(pos('测试数量'),pos('测试时段准确'))
        self.assertLess(pos('测试时段准确'),success)
        self.assertLess(success,pos('当天日程'))
        self.assertLess(success,pos('新建日程'))
        for end,ok in [('2026-12-15 16:00',True),('2026-12-15 17:00',False),('2026-12-16 16:00',False)]:
            text='2026-12-15|2026-12-15 15:00|'+end
            self.assertEqual(bool(re.search(TEST_PAIR.replace(r'\z',r'\Z'),text)),ok)
        for tag,*_ in API_ERRORS:
            i=pos('错误分类 '+tag)
            self.assertEqual(actions[i+3]['WFWorkflowActionIdentifier'],PREFIX+'exit')
            self.assertNotIn('OutputUUID',str(params[i+2]))

    def test_network_and_ui(self):
        for options in ({},{'custom':True}):
            steps=build(**options)['WFWorkflowActions']
            p=[x['WFWorkflowActionParameters'] for x in steps]
            def pos(name):
                return next(i for i,x in enumerate(p) if x.get('CustomOutputName')==name)
            self.assertLess(pos('日程原文'),pos('本机敏感检查'))
            self.assertLess(pos('本机敏感检查'),pos('清理密钥'))
            self.assertEqual(steps[pos('本机敏感检查')+3]['WFWorkflowActionIdentifier'],PREFIX+'exit')
            editor=p[pos('编辑原文')]
            self.assertTrue(editor['WFAllowsMultilineText'])
            self.assertIn('OutputUUID',str(editor['WFAskActionDefaultAnswer']))
            self.assertLess(pos('编辑原文'),pos('编辑后本机敏感检查'))
            self.assertLess(pos('编辑后本机敏感检查'),pos('模型响应'))
            original=p[pos('编辑原文' if options else '最终原文')]['UUID']
            for name in ['模型响应','原文分段','完整备注']:
                self.assertIn(original,str(p[pos(name)]))
            self.assertEqual(steps[-1]['WFWorkflowActionIdentifier'],PREFIX+'nothing')
            for action in steps:
                fields=action['WFWorkflowActionParameters']
                if action['WFWorkflowActionIdentifier']==PREFIX+'notification':
                    self.assertNotIn('OutputUUID',str(fields))
                if action['WFWorkflowActionIdentifier'] in [PREFIX+'notification',PREFIX+'alert']:
                    for forbidden in ('清理密钥','单次密钥','诊断信息','错误原因','模型响应'):
                        self.assertNotIn(forbidden,str(fields))
        settings=build(launcher=True)['WFWorkflowActions']
        for title in ('重置 Tocal 偏好？','发送给所选模型？'):
            self.assertTrue(any(a['WFWorkflowActionParameters'].get('WFAlertActionTitle')==title
                and a['WFWorkflowActionParameters']['WFAlertActionCancelButtonShown'] for a in settings))

    def test_preview_controls(self):
        self.assertEqual(list(spec.REMINDERS.values()),['-1','0','5','10','15','30','60','120','1440','custom'])
        actions=build()['WFWorkflowActions']
        p=[a['WFWorkflowActionParameters'] for a in actions]
        named={params['CustomOutputName']:params for params in p if 'CustomOutputName' in params}
        def pattern(n):
            return named[n]['WFMatchTextPattern'].replace(r'\z',r'\Z')
        for day,retry,source in itertools.product((False,True),repeat=3):
            menu=spec.review_actions(day,retry,source)
            self.assertTrue(any(x.get('WFMenuItems')==list(menu) for x in p))
            self.assertEqual(list(menu.values())[0],'day' if day else 'save')
            self.assertEqual('retry' in menu.values(),retry)
            self.assertEqual('source' in menu.values(),source)
            v=menu['修改日程与提醒']
            self.assertRegex(v,pattern('确认写入'))
            self.assertRegex(v+'|智能确认',pattern('使用系统编辑器'))
            self.assertEqual(bool(re.search(pattern('选择全天'),v)),day)
        self.assertEqual(named['所选类型']['WFItemIndex'],named['所选时段']['WFItemIndex'])
        self.assertEqual(named['所选类型']['WFInput']['Value']['VariableName'],'已核对类型')
        self.assertEqual(named['全天选项优先']['text'],spec.text(dict(Type='ActionOutput',OutputUUID=named['所选类型']['UUID'],OutputName='所选类型')))
        self.assertNotRegex('不是全天',pattern('原文含全天'))
        self.assertRegex('明天全天',pattern('原文含全天'))
        trigger=named['尚未写入']['UUID']
        self.assertTrue(any(x.get('WFCondition')==101 and trigger in str(x) for x in p))

    def test_input_paths(self):
        actions = build()['WFWorkflowActions']
        names = [a['WFWorkflowActionIdentifier'][len(PREFIX):] for a in actions]
        params = [a['WFWorkflowActionParameters'] for a in actions]
        self.assertEqual(names.count('getclipboard'),1)
        self.assertFalse(build()['WFWorkflowTypes'])
        self.assertLess(names.index('getclipboard'),names.index('extracttextfromimage'))
        self.assertLess(names.index('extracttextfromimage'),names.index('downloadurl'))
        for flow in [build(),build(launcher=True),build(custom=True)]:
            for a in flow['WFWorkflowActions']:
                self.assertNotIn(a['WFWorkflowActionIdentifier'][len(PREFIX):],
                                 ('takescreenshot','selectphoto','savetocameraroll','vibrate'))
                self.assertNotIn('识别模式', a['WFWorkflowActionParameters'].get('WFMenuItems',[]))
        pos=lambda label: next(i for i,p in enumerate(params) if p.get('CustomOutputName')==label)
        menu=next(i for i,p in enumerate(params) if p.get('WFMenuItems')==list(spec.REVIEW_ACTIONS))
        self.assertLess(pos('图片预览'),menu)
        self.assertLess(pos('始终预览'),menu)
        self.assertEqual(params[names.index('previewdocument')]['WFInput']['Value']['OutputName'],'最终原文')
        self.assertLess(menu,pos('返回确认'))
        self.assertLess(pos('返回确认'),pos('确认写入'))
        self.assertEqual(names[pos('确认写入')+2],'exit')
        self.assertLess(pos('确认写入'),pos('检查重复'))
        self.assertLess(pos('检查重复'),pos('当天日程'))
        self.assertLess(pos('保留原文'),pos('完整备注'))
        self.assertLess(pos('完成通知'),names.index('notification'))
        self.assertEqual(names.count('addnewevent'),8)
        for name,p in zip(names,params):
            if name=='addnewevent':
                self.assertEqual(p['WFCalendarItemShowComposeSheet'],'编辑' in p['CustomOutputName'])
                self.assertEqual(p['ShowWhenRun'],p['WFCalendarItemShowComposeSheet'])
        body=str(params[pos('模型响应')]['WFJSONValues'])
        self.assertIn('默认时长',body)
        self.assertNotIn('日程偏好',body)

    def test_written_day_and_all_day(self):
        for text,expected in [('明天（2026年12月20日）全天休假','2026年12月20日'),
                              ('今天 1月2号','1月2号'),('明天 12/20','12/20'),('明天 2027-01-03','2027-01-03'),
                              ('明天下午3点在3楼开会',None),('后天 15:00–16:00',None)]:
            hit=re.search(spec.WRITTEN_DATE,text)
            self.assertEqual(hit[0] if hit else None,expected)
        self.assertIsNone(re.search(spec.ALL_DAY_WORD,'不是全天'))
        self.assertTrue(re.search(spec.ALL_DAY_WORD,'明天全天出差'))
        actions=build()['WFWorkflowActions']
        p=[x['WFWorkflowActionParameters'] for x in actions]
        pos=lambda label:next(i for i,x in enumerate(p) if x.get('CustomOutputName')==label)
        self.assertLess(pos('优先日期'),pos('日期一致'))
        self.assertLess(pos('核对后时段'),pos('日程预览'))
        self.assertLess(pos('所选时段'),pos('写入开始'))
        self.assertLess(pos('写入结束'),pos('检查重复'))
        self.assertEqual(p[pos('全天结束边界')]['WFTextActionText']['Value']['string'][-5:],'23:59')
        for action in actions:
            if action['WFWorkflowActionIdentifier']==PREFIX+'addnewevent':
                a=action['WFWorkflowActionParameters']
                self.assertEqual(a['WFCalendarItemAllDay'],a['CustomOutputName'].startswith('全天'))
                for key,label in [('WFCalendarItemStartDate','写入开始'),('WFCalendarItemEndDate','写入结束')]:
                    ref=next(iter(a[key]['Value']['attachmentsByRange'].values()))
                    self.assertEqual(ref['OutputUUID'],p[pos(label)]['UUID'])

    def test_event_preferences(self):
        pattern=preference_pattern(True).replace(r'\z',r'\Z')
        self.assertRegex('deepseek-v4-pro|15|p1-fast',pattern)
        self.assertNotRegex('deepseek-v4-pro|15|未知|p1-fast',pattern)
        for values in itertools.product(*spec.EVENT_PREFS.values()):
            prefs=' · '.join(values)
            state='deepseek-v4-pro|15|'+prefs+'|p1-review'
            self.assertRegex(state,pattern)
            self.assertEqual(re.findall(MINUTES_PATTERN.replace(r'\z',r'\Z'),state),['15'])
            self.assertEqual(re.findall(r'\d+分钟',prefs),[values[1]])
            for field,options in enumerate(spec.EVENT_PREFS.values()):
                self.assertEqual(re.findall(spec.alternatives(options),prefs),[values[field]])
        self.assertEqual(spec.DEFAULT_PREFS,'智能确认 · 60分钟 · 开启查重 · 不附原文 · 开启通知 · 系统默认')

    def test_all_build_modes(self):
        for flags in ({},{'connection':True},{'undo':True},{'launcher':True},{'launcher':'url'},{'custom':True},{'test':True}):
            workflow = build(**flags)
            self.assertEqual(workflow,plistlib.loads(plistlib.dumps(workflow)))
            known = set()
            def check_refs(node):
                if isinstance(node,dict):
                    if 'OutputUUID' in node:
                        self.assertIn(node['OutputUUID'],known)
                    for value in node.values():
                        check_refs(value)
                elif isinstance(node,list):
                    for value in node:
                        check_refs(value)
            groups = []
            for action in workflow['WFWorkflowActions']:
                p = action['WFWorkflowActionParameters']
                check_refs(p)
                if 'UUID' in p:
                    known.add(p['UUID'])
                if 'WFControlFlowMode' not in p:
                    continue
                group = (action['WFWorkflowActionIdentifier'],p['GroupingIdentifier'])
                if p['WFControlFlowMode']==0:
                    groups.append(group)
                else:
                    self.assertEqual(groups[-1],group)
                    if p['WFControlFlowMode']==2:
                        groups.pop()
            self.assertFalse(groups)


if __name__ == '__main__':
    unittest.main()
