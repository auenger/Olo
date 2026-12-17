// Pi proposes one edit. Only Olo Hub validates and persists it after agent_settled.
// This tool has no filesystem, network or general-purpose command handler.
export default function (pi) {
  pi.on("before_provider_request", ({payload}) => {
    if (payload?.model?.startsWith("local-qwen-mlx/") && Array.isArray(payload.messages)) {
      return {...payload, temperature:0.1,
        chat_template_kwargs:{...payload.chat_template_kwargs,enable_thinking:false}};
    }
  });
  pi.registerTool({
    name: "manage_memory",
    label: "长期记忆",
    description: "用户主动陈述长期偏好、称呼、习惯时自主 remember，修正过时记录用 update，要求遗忘或明确不再适用时用 forget。只处理当前用户原话，不记录临时请求、敏感信息、他人隐私或推测。不能修改手动笔记。每轮最多一次，附简短口语回复。",
    parameters: {
      type: "object", additionalProperties: false,
      properties: {
        action: {type:"string", enum:["remember","update","forget"]},
        id: {type:"integer", minimum:0, description:"新增填 0，更新和遗忘填自动记忆编号"},
        quote: {type:"string", minLength:2, maxLength:100, description:"逐字摘录当前用户原话中的事实或遗忘依据，不包含背景和历史"},
        reply: {type:"string", minLength:1, maxLength:180, description:"本次操作成功后给用户的自然口语答复"}
      },
      required: ["action","id","quote","reply"]
    },
    async execute(_id, args) {
      return {content:[{type:"text",text:"已提交给 Olo 检查。"}],details:args,terminate:true};
    }
  });
}
